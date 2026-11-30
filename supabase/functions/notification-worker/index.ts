const enc = new TextEncoder();
const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
const pemBytes = (pem: string) => Uint8Array.from(atob(pem.replace(/\\n/g, '\n').replace(/-----[^-]+-----/g, '').replace(/\s/g, '')), c => c.charCodeAt(0));
async function apnsJWT(): Promise<string> {
  const keyID = Deno.env.get('APNS_KEY_ID'), team = Deno.env.get('APNS_TEAM_ID'), pem = Deno.env.get('APNS_PRIVATE_KEY');
  if (!keyID || !team || !pem || !Deno.env.get('APNS_TOPIC')) throw new Error('apns:provider_unconfigured');
  const key = await crypto.subtle.importKey('pkcs8', pemBytes(pem), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const payload = `${b64(enc.encode(JSON.stringify({ alg: 'ES256', kid: keyID })))}.${b64(enc.encode(JSON.stringify({ iss: team, iat: Math.floor(Date.now() / 1000) })))}`;
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, enc.encode(payload));
  return `${payload}.${b64(new Uint8Array(sig))}`;
}
let fcmCache: { fingerprint: string; token: string; until: number; project: string } | undefined;
async function fcmAuthorization(): Promise<{ token: string; project: string }> {
  const secret = Deno.env.get('FCM_SERVICE_ACCOUNT_JSON');
  if (!secret) throw new Error('fcm:provider_unconfigured');
  // Cache identity includes the secret fingerprint, so a rotated service account is respected.
  const fingerprint = b64(new Uint8Array(await crypto.subtle.digest('SHA-256', enc.encode(secret))));
  if (fcmCache?.fingerprint === fingerprint && fcmCache.until > Date.now()) return fcmCache;
  const account = JSON.parse(secret);
  if (!account.client_email || !account.private_key || typeof account.project_id !== 'string' || !/^[a-z0-9-]+$/.test(account.project_id)) throw new Error('fcm:provider_unconfigured');
  const now = Math.floor(Date.now() / 1000);
  const data = `${b64(enc.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })))}.${b64(enc.encode(JSON.stringify({ iss: account.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 })))}`;
  const key = await crypto.subtle.importKey('pkcs8', pemBytes(account.private_key), { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = b64(new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(data))));
  const result = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${data}.${sig}` }) });
  if (!result.ok) throw new Error('fcm:oauth_configuration_error');
  const payload = await result.json();
  if (typeof payload.access_token !== 'string') throw new Error('fcm:oauth_configuration_error');
  fcmCache = { fingerprint, token: payload.access_token, project: account.project_id, until: Date.now() + Math.min(3300, Number(payload.expires_in) || 3300) * 1000 };
  return fcmCache;
}
const query = (value: string) => encodeURIComponent(value);
function retryDelay(result: Response): number {
  const value = result.headers.get('retry-after');
  if (!value) return 0;
  const seconds = Number(value);
  return Number.isFinite(seconds) ? Math.max(0, seconds) : Math.max(0, (Date.parse(value) - Date.now()) / 1000) || 0;
}
Deno.serve(async (request: Request) => {
  const expected = Deno.env.get('NOTIFICATION_WORKER_SECRET');
  if (!expected || request.headers.get('x-worker-secret') !== expected) return new Response('Unauthorized', { status: 401 });
  const base = Deno.env.get('SUPABASE_URL')!, admin = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const headers = { apikey: admin, authorization: `Bearer ${admin}`, 'content-type': 'application/json' };
  async function api(path: string, method = 'GET', body?: unknown): Promise<any> {
    const requestHeaders = path.startsWith('notification_deliveries?on_conflict=') ? { ...headers, prefer: 'resolution=ignore-duplicates,return=minimal' } : headers;
    const response = await fetch(`${base}/rest/v1/${path}`, { method, headers: requestHeaders, body: body === undefined ? undefined : JSON.stringify(body) });
    if (!response.ok) throw new Error(`database:${response.status}`);
    const data = await response.text();
    return data ? JSON.parse(data) : null;
  }
  const failed_by_provider: Record<string, number> = { apns: 0, fcm: 0 };
  let delivered = 0;
  try {
    // Cleanup is durable and independent of APNs configuration. Keep failed keys
    // queued for the next scheduled invocation; the Storage API handles missing files.
    const media = await api('session_media_deletions?select=object_key&order=created_at.asc&limit=100');
    for (const row of media) {
      try {
        const removed = await fetch(`${base}/storage/v1/object/session-photos`, {
          method: 'DELETE', headers, body: JSON.stringify({ prefixes: [row.object_key] })
        });
        if (removed.ok) await api(`session_media_deletions?object_key=eq.${query(row.object_key)}`, 'DELETE');
      } catch { /* Retry on the next invocation, including after a worker crash. */ }
    }
    const batch = await api('rpc/claim_notifications', 'POST', { batch_size: 25 });
    // Load configuration only for devices actually being sent; a broken APNs key cannot block FCM.
    let apns: Promise<string> | undefined;
    for (const job of batch) {
      let nextDelay = Math.min(3600, 30 * 2 ** Math.min(job.attempts, 7));
      try {
        const [note] = await api(`notifications?id=eq.${query(job.id)}&select=*`);
        if (!note) continue; // A deleted session also removes its queued notifications.
        // Session-day reminders and "New open mat near you" are quiet pushes.
        const quiet = note.kind === 'session_today' || note.kind === 'open_mat_nearby';
        if (note.kind === 'open_mat_nearby') {
          const [mat] = await api(`open_mats?id=eq.${query(note.entity_id)}&select=status`);
          if (mat?.status !== 'live') {
            await api(`notification_outbox?id=eq.${query(job.id)}`, 'PATCH', { delivered_at: new Date().toISOString(), last_error: null });
            continue;
          }
        }
        if (note.kind === 'session_today') {
          const [session] = await api(`sessions?id=eq.${query(note.entity_id)}&select=status,starts_at`);
          const [participant] = session?.status === 'planned' && Date.parse(session.starts_at) > Date.now()
            ? await api(`session_participants?session_id=eq.${query(note.entity_id)}&user_id=eq.${query(note.recipient)}&select=rsvp`) : [];
          if (participant?.rsvp !== 'going') {
            await api(`notification_outbox?id=eq.${query(job.id)}`, 'PATCH', { delivered_at: new Date().toISOString(), last_error: null });
            continue;
          }
        }
        const [settings] = await api(`account_settings?user_id=eq.${query(note.recipient)}&select=push_enabled`);
        const devices = settings?.push_enabled === false ? [] : await api(`device_tokens?user_id=eq.${query(note.recipient)}&select=*`);
        const previous = devices.length ? await api(`notification_deliveries?notification_id=eq.${query(note.id)}&select=token`) : [];
        const done = new Set(previous.map((row: { token: string }) => row.token));
        const [actor] = note.actor ? await api(`profiles?id=eq.${query(note.actor)}&select=name`) : [];
        const line = actor?.name ? `${actor.name} ${note.message}` : note.message;
        // A decline note (or any other quote) follows the line, as it does in the app.
        const body = note.quote ? `${line} · “${note.quote}”` : line;
        const failures: string[] = [];
        for (const device of devices) {
          if (done.has(device.token)) continue;
          const provider = device.provider || 'apns';
          try {
            let result: Response;
            const data = { kind: note.kind, entity_id: note.entity_id || '', actor: note.actor || '', recipient: note.recipient, notification_id: note.id };
            if (provider === 'fcm') {
              const auth = await fcmAuthorization();
              const invites = ['invite', 'joined', 'declined', 'friend', 'goal_share'].includes(note.kind);
              result = await fetch(`https://fcm.googleapis.com/v1/projects/${auth.project}/messages:send`, { method: 'POST', headers: { authorization: `Bearer ${auth.token}`, 'content-type': 'application/json' }, body: JSON.stringify({ message: { token: device.token, notification: { title: note.title || 'Mat Monkey', body }, data, android: { priority: quiet ? 'NORMAL' : 'HIGH', collapse_key: job.id, notification: { channel_id: quiet ? 'session_reminders' : invites ? 'invites' : 'social', tag: job.id, click_action: 'OPEN_NOTIFICATION' } } } }) });
            } else if (provider === 'apns') {
              apns ??= apnsJWT();
              const jwt = await apns;
              const host = device.environment === 'production' ? 'api.push.apple.com' : 'api.sandbox.push.apple.com';
              result = await fetch(`https://${host}/3/device/${query(device.token)}`, { method: 'POST', headers: { authorization: `bearer ${jwt}`, 'apns-topic': Deno.env.get('APNS_TOPIC')!, 'apns-push-type': 'alert', 'apns-collapse-id': job.id }, body: JSON.stringify({ aps: { alert: { title: note.title || 'Mat Monkey', body }, 'thread-id': note.kind, ...(quiet ? { 'interruption-level': 'passive' } : { sound: 'default' }) }, ...data }) });
            } else throw new Error('unknown_provider');
            const failure = result.ok ? {} : await result.json().catch(() => ({}));
            const fcmCode = failure.error?.details?.find((item: { '@type'?: string; errorCode?: string }) => item['@type'] === 'type.googleapis.com/google.firebase.fcm.v1.FcmError')?.errorCode;
            // INVALID_ARGUMENT alone can mean a broken payload: never erase a token on that basis.
            const invalid = provider === 'apns'
              ? result.status === 410 || (result.status === 400 && ['BadDeviceToken', 'DeviceTokenNotForTopic'].includes(failure.reason))
              : result.status === 404 && fcmCode === 'UNREGISTERED';
            if (invalid) { await api(`device_tokens?token=eq.${query(device.token)}`, 'DELETE'); continue; }
            if (!result.ok) {
              nextDelay = Math.max(nextDelay, retryDelay(result));
              throw new Error(`${provider}:${result.status}:${fcmCode || failure.reason || 'send_failed'}`);
            }
            // A database failure after a send may still cause a repeat; provider collapse IDs dedupe display.
            await api('notification_deliveries?on_conflict=notification_id,token', 'POST', { notification_id: note.id, token: device.token });
            delivered++;
          } catch (error) {
            failed_by_provider[provider] = (failed_by_provider[provider] || 0) + 1;
            // Only fixed error codes go into logs/outbox; never provider payloads, names, or tokens.
            const reason = error instanceof Error && /^[a-zA-Z0-9_:-]+$/.test(error.message) ? error.message : `${provider}:configuration_or_network_error`;
            failures.push(reason);
          }
        }
        if (failures.length) throw new Error(failures.join(','));
        await api(`notification_outbox?id=eq.${query(job.id)}`, 'PATCH', { delivered_at: new Date().toISOString(), last_error: null });
      } catch (error) {
        const abandoned = job.attempts >= 10;
        const reason = error instanceof Error ? error.message : 'delivery_failed';
        await api(`notification_outbox?id=eq.${query(job.id)}`, 'PATCH', abandoned
          ? { delivered_at: new Date().toISOString(), last_error: 'abandoned:' + reason }
          : { last_error: reason, next_attempt: new Date(Date.now() + nextDelay * 1000).toISOString() });
      }
    }
    return Response.json({ processed: batch.length, delivered, failed_by_provider });
  } catch { return new Response('Notification worker failed; check configuration and retry', { status: 500 }); }
});
