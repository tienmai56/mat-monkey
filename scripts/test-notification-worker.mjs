import assert from 'node:assert/strict';
import test from 'node:test';

// Real signing with an ephemeral local key; every database/APNs request is mocked.
const key = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const pem = '-----BEGIN PRIVATE KEY-----\n' + Buffer.from(await crypto.subtle.exportKey('pkcs8', key.privateKey)).toString('base64') + '\n-----END PRIVATE KEY-----';
const env = {
  NOTIFICATION_WORKER_SECRET: 'test-worker-secret', SUPABASE_URL: 'https://example.invalid',
  SUPABASE_SERVICE_ROLE_KEY: 'test-service-key', APNS_KEY_ID: 'test-key',
  APNS_TEAM_ID: 'test-team', APNS_PRIVATE_KEY: pem, APNS_TOPIC: 'test.app',
};
let handler;
globalThis.Deno = { env: { get: name => env[name] }, serve: callback => { handler = callback; } };
await import('../supabase/functions/notification-worker/index.ts');
const request = () => new Request('https://example.invalid/worker', { headers: { 'x-worker-secret': env.NOTIFICATION_WORKER_SECRET } });

test('worker rejects unauthenticated requests before reading notifications', async t => {
  t.mock.method(globalThis, 'fetch', () => { throw new Error('No requests expected'); });
  assert.equal((await handler(new Request('https://example.invalid/worker'))).status, 401);
});

for (const note of [
  { kind: 'session_photo', entity_id: 'session-id', message: 'posted a photo in Open mat' },
  { kind: 'comment', entity_id: 'post-id', message: 'commented on a memory you commented on' },
  { kind: 'mention', entity_id: 'post-id', message: 'mentioned you in a comment' },
  { kind: 'goal_update', entity_id: 'goal-id', message: 'updated Single leg finish' },
  // A decline carries the guest's optional note as its quote, after the line.
  { kind: 'declined', entity_id: 'session-id', message: "can't make Open mat", quote: 'Nursing an injury.' },
  { kind: 'declined', entity_id: 'session-id', message: "can't make Open mat", quote: null },
]) {
 for (const enabled of [true, false]) {
  test(`${note.kind}${note.quote ? ' with a quote' : ''} push ${enabled ? 'delivers with the entity to open' : 'respects disabled notifications'}`, async t => {
    let pushes = 0;
    let deviceReads = 0;
    let delivered = false;
    t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
      const { hostname, pathname } = new URL(url);
      if (pathname === '/rest/v1/session_media_deletions') return Response.json([]);
      if (hostname === 'api.sandbox.push.apple.com') {
        pushes++;
        assert.equal(options.headers['apns-collapse-id'], 'note-id');
        const payload = JSON.parse(options.body);
        assert.equal(payload.kind, note.kind);
        assert.equal(payload.entity_id, note.entity_id);
        assert.equal(payload.aps['thread-id'], note.kind);
        assert.equal(payload.aps.alert.body, note.quote ? `Sarah ${note.message} · “${note.quote}”` : `Sarah ${note.message}`);
        return new Response(null, { status: 200 });
      }
      switch (pathname) {
        case '/rest/v1/rpc/claim_notifications': return Response.json([{ id: 'note-id', attempts: 1 }]);
        case '/rest/v1/notifications': return Response.json([{ id: 'note-id', recipient: 'hippo', actor: 'sarah', ...note }]);
        case '/rest/v1/account_settings': return Response.json([{ push_enabled: enabled }]);
        case '/rest/v1/device_tokens': deviceReads++; return Response.json([{ token: 'device-token', environment: 'sandbox' }]);
        case '/rest/v1/notification_deliveries': return options.method === 'POST' ? new Response(null, { status: 201 }) : Response.json([]);
        case '/rest/v1/profiles': return Response.json([{ name: 'Sarah' }]);
        case '/rest/v1/notification_outbox':
          assert.equal(options.method, 'PATCH');
          assert.ok(JSON.parse(options.body).delivered_at);
          delivered = true;
          return new Response(null, { status: 204 });
        default: throw new Error(`Unexpected request: ${url}`);
      }
    });
    assert.equal((await handler(request())).status, 200);
    assert.equal(pushes, enabled ? 1 : 0);
    assert.equal(deviceReads, enabled ? 1 : 0);
    assert.ok(delivered);
  });
 }
}

const rsa = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1,0,1]), hash: 'SHA-256' }, true, ['sign','verify']);
const rsaPem = '-----BEGIN PRIVATE KEY-----\n' + Buffer.from(await crypto.subtle.exportKey('pkcs8',rsa.privateKey)).toString('base64') + '\n-----END PRIVATE KEY-----';
const fcmAccount = JSON.stringify({ project_id:'android-test', client_email:'test@android-test.iam.gserviceaccount.com', private_key:rsaPem });
function mixedMock(t, { statuses = [200], errorCode = 'UNAVAILABLE', attempts = 1, apnsConfigured = true, retryAfter = null, apnsStatus = 200, kind = 'invite', matStatus = 'live' } = {}) {
  const oldFcm = env.FCM_SERVICE_ACCOUNT_JSON, oldApns = env.APNS_PRIVATE_KEY;
  env.FCM_SERVICE_ACCOUNT_JSON = fcmAccount;
  if (!apnsConfigured) delete env.APNS_PRIVATE_KEY;
  t.after(() => { env.APNS_PRIVATE_KEY = oldApns; if (oldFcm === undefined) delete env.FCM_SERVICE_ACCOUNT_JSON; else env.FCM_SERVICE_ACCOUNT_JSON = oldFcm; });
  const state = { apns:0, fcm:0, receipts:new Set(), deleted:[], outbox:[], payload:null };
  t.mock.method(globalThis,'fetch',async (url, options = {}) => {
    const target = new URL(url);
    if (target.hostname === 'oauth2.googleapis.com') return Response.json({ access_token:'ephemeral-oauth-token', expires_in:3600 });
    if (target.hostname.includes('push.apple.com')) {
      state.apns++;
      assert.equal(JSON.parse(options.body).recipient, 'recipient');
      return apnsStatus === 200 ? new Response(null,{status:200}) : Response.json({reason:'BadDeviceToken'},{status:apnsStatus});
    }
    if (target.hostname === 'fcm.googleapis.com') {
      state.payload = JSON.parse(options.body);
      assert.equal(state.payload.message.data.recipient,'recipient');
      assert.equal(state.payload.message.android.notification.tag,'mixed-note');
      assert.equal(options.headers.authorization,'Bearer ephemeral-oauth-token');
      const status = statuses[Math.min(state.fcm++,statuses.length-1)];
      return status === 200 ? Response.json({name:'delivered'}) : Response.json({error:{status:errorCode,details:[{'@type':'type.googleapis.com/google.firebase.fcm.v1.FcmError',errorCode}]}},{status,headers:retryAfter ? {'retry-after':retryAfter} : {}});
    }
    switch (target.pathname) {
      case '/rest/v1/session_media_deletions': return Response.json([]);
      case '/rest/v1/rpc/claim_notifications': return Response.json([{id:'mixed-note',attempts}]);
      case '/rest/v1/notifications': return Response.json([{id:'mixed-note',recipient:'recipient',actor:'actor',kind,entity_id:'session-id',message:'invited you to train'}]);
      case '/rest/v1/open_mats': return Response.json(matStatus ? [{status:matStatus}] : []);
      case '/rest/v1/sessions': return Response.json([{status:'planned',starts_at:new Date(Date.now()+3600000).toISOString()}]);
      case '/rest/v1/session_participants': return Response.json([{rsvp:'going'}]);
      case '/rest/v1/account_settings': return Response.json([{push_enabled:true}]);
      case '/rest/v1/profiles': return Response.json([{name:'Training partner'}]);
      case '/rest/v1/device_tokens':
        if (options.method === 'DELETE') { state.deleted.push(target.searchParams.get('token')); return new Response(null,{status:204}); }
        return Response.json([{provider:'apns',token:'apns-token',environment:'sandbox'},{provider:'fcm',token:'fcm-token',environment:'production'}]);
      case '/rest/v1/notification_deliveries':
        if (options.method === 'POST') { state.receipts.add(JSON.parse(options.body).token); assert.ok(options.headers.prefer.includes('ignore-duplicates')); return new Response(null,{status:201}); }
        return Response.json([...state.receipts].map(token => ({token})));
      case '/rest/v1/notification_outbox': state.outbox.push(JSON.parse(options.body)); return new Response(null,{status:204});
      default: throw new Error(`Unexpected request: ${url}`);
    }
  });
  return state;
}
test('mixed providers receive the correct payload and separate channels',async t => {
  const state = mixedMock(t);
  const result = await handler(request());
  assert.equal(result.status,200);
  assert.equal(state.apns,1); assert.equal(state.fcm,1); assert.equal(state.receipts.size,2);
  assert.equal(state.payload.message.android.notification.channel_id,'invites');
  assert.deepEqual(await result.json(),{processed:1,delivered:2,failed_by_provider:{apns:0,fcm:0}});
});
test('missing APNs secrets do not block Android delivery',async t => {
  const state = mixedMock(t,{apnsConfigured:false});
  const result = await handler(request());
  assert.equal(state.fcm,1); assert.equal(state.apns,0);
  assert.equal(state.outbox[0].delivered_at,undefined);
  assert.equal((await result.json()).failed_by_provider.apns,1);
  assert.ok(state.receipts.has('fcm-token'));
});
test('FCM retry skips an already delivered iOS device',async t => {
  const state = mixedMock(t,{statuses:[503,200]});
  await handler(request()); await handler(request());
  assert.equal(state.apns,1); assert.equal(state.fcm,2);
  assert.ok(state.outbox[1].delivered_at); assert.equal(state.receipts.size,2);
});
test('FCM UNREGISTERED deletes only the stale token',async t => {
  const state = mixedMock(t,{statuses:[404],errorCode:'UNREGISTERED'});
  await handler(request());
  assert.deepEqual(state.deleted,['eq.fcm-token']); assert.ok(state.outbox[0].delivered_at);
});
for (const [status,errorCode] of [[400,'INVALID_ARGUMENT'],[403,'SENDER_ID_MISMATCH'],[403,'PERMISSION_DENIED']]) {
  test(`FCM ${errorCode} preserves the token for configuration repair`,async t => {
    const state = mixedMock(t,{statuses:[status],errorCode});
    await handler(request()); assert.equal(state.deleted.length,0); assert.equal(state.outbox[0].delivered_at,undefined);
  });
}
test('APNs BadDeviceToken is removed while Android still receives',async t => {
  const state = mixedMock(t,{apnsStatus:400}); await handler(request());
  assert.deepEqual(state.deleted,['eq.apns-token']); assert.equal(state.fcm,1); assert.ok(state.outbox[0].delivered_at);
});
test('provider Retry-After controls retry scheduling',async t => {
  const before = Date.now(); const state = mixedMock(t,{statuses:[429],retryAfter:'1800'}); await handler(request());
  assert.ok(Date.parse(state.outbox[0].next_attempt) >= before+1800*1000);
});
test('retry attempt cap retires outbox work without deleting in-app notifications',async t => {
  const state = mixedMock(t,{statuses:[503],attempts:10}); await handler(request());
  assert.ok(state.outbox[0].delivered_at); assert.ok(state.outbox[0].last_error.startsWith('abandoned:'));
  assert.equal(state.deleted.length,0);
});

test('session-day reminder uses its own title, no actor and arrives quietly', async t => {
  let payload;
  t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
    const { hostname, pathname } = new URL(url);
    if (pathname === '/rest/v1/session_media_deletions') return Response.json([]);
    if (hostname === 'api.sandbox.push.apple.com') { payload = JSON.parse(options.body); return new Response(null, { status: 200 }); }
    switch (pathname) {
      case '/rest/v1/rpc/claim_notifications': return Response.json([{ id: 'note-id', attempts: 0 }]);
      case '/rest/v1/notifications': return Response.json([{ id: 'note-id', recipient: 'hippo', actor: null, kind: 'session_today', entity_id: 'session-id',
        title: 'Today: Open mat', message: '6:30 PM at Atos SF. Cancel plans, not training.' }]);
      case '/rest/v1/sessions': return Response.json([{ status: 'planned', starts_at: '2099-03-15T01:30:00Z' }]);
      case '/rest/v1/session_participants': return Response.json([{ rsvp: 'going' }]);
      case '/rest/v1/account_settings': return Response.json([{ push_enabled: true }]);
      case '/rest/v1/device_tokens': return Response.json([{ token: 'device-token', environment: 'sandbox' }]);
      case '/rest/v1/notification_deliveries': return options.method === 'POST' ? new Response(null, { status: 201 }) : Response.json([]);
      case '/rest/v1/notification_outbox': return new Response(null, { status: 204 });
      default: throw new Error(`Unexpected request: ${url}`);
    }
  });
  assert.equal((await handler(request())).status, 200);
  assert.deepEqual(payload.aps.alert, { title: 'Today: Open mat', body: '6:30 PM at Atos SF. Cancel plans, not training.' });
  assert.equal(payload.aps['interruption-level'], 'passive');
  assert.equal(payload.aps.sound, undefined);
  assert.equal(payload.kind, 'session_today');
  assert.equal(payload.entity_id, 'session-id');
});

for (const scenario of [
  { name: 'cancelled session', session: { status: 'cancelled', starts_at: '2099-03-15T01:30:00Z' }, participants: [{ rsvp: 'going' }] },
  { name: 'completed session', session: { status: 'completed', starts_at: '2099-03-15T01:30:00Z' }, participants: [{ rsvp: 'going' }] },
  { name: 'missing session', session: null, participants: [{ rsvp: 'going' }] },
  { name: 'started session', session: { status: 'planned', starts_at: '2000-03-15T01:30:00Z' }, participants: [{ rsvp: 'going' }] },
  { name: 'declined RSVP', session: { status: 'planned', starts_at: '2099-03-15T01:30:00Z' }, participants: [{ rsvp: 'declined' }] },
  { name: 'unanswered invitation', session: { status: 'planned', starts_at: '2099-03-15T01:30:00Z' }, participants: [{ rsvp: 'invited' }] },
  { name: 'removed participant', session: { status: 'planned', starts_at: '2099-03-15T01:30:00Z' }, participants: [] },
]) {
  test(`session-day retry skips a ${scenario.name} and completes the outbox job`, async t => {
    let pushes = 0, deviceReads = 0, completed = false;
    t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
      const { hostname, pathname, searchParams } = new URL(url);
      if (pathname === '/rest/v1/session_media_deletions') return Response.json([]);
      if (hostname === 'api.sandbox.push.apple.com') { pushes++; return new Response(null, { status: 200 }); }
      switch (pathname) {
        case '/rest/v1/rpc/claim_notifications': return Response.json([{ id: 'note-id', attempts: 4 }]);
        case '/rest/v1/notifications': return Response.json([{ id: 'note-id', recipient: 'hippo', actor: null, kind: 'session_today', entity_id: 'session-id',
          title: 'Today: Open mat', message: '6:30 PM at Atos SF.' }]);
        case '/rest/v1/sessions':
          assert.equal(searchParams.get('id'), 'eq.session-id');
          return Response.json(scenario.session ? [scenario.session] : []);
        case '/rest/v1/session_participants':
          assert.equal(searchParams.get('session_id'), 'eq.session-id');
          assert.equal(searchParams.get('user_id'), 'eq.hippo');
          return Response.json(scenario.participants);
        case '/rest/v1/account_settings': return Response.json([{ push_enabled: true }]);
        case '/rest/v1/device_tokens': deviceReads++; return Response.json([{ token: 'device-token', environment: 'sandbox' }]);
        case '/rest/v1/notification_outbox':
          const patch = JSON.parse(options.body);
          assert.equal(options.method, 'PATCH');
          assert.ok(patch.delivered_at);
          assert.equal(patch.last_error, null);
          completed = true;
          return new Response(null, { status: 204 });
        default: throw new Error(`Unexpected request: ${url}`);
      }
    });
    assert.equal((await handler(request())).status, 200);
    assert.equal(pushes, 0);
    assert.equal(deviceReads, 0);
    assert.ok(completed);
  });
}

test('session-day eligibility read failures retry before checking cancellation again', async t => {
  let unavailable = true, pushes = 0;
  const patches = [];
  t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
    const { hostname, pathname } = new URL(url);
    if (pathname === '/rest/v1/session_media_deletions') return Response.json([]);
    if (hostname === 'api.sandbox.push.apple.com') { pushes++; return new Response(null, { status: 200 }); }
    switch (pathname) {
      case '/rest/v1/rpc/claim_notifications': return Response.json([{ id: 'note-id', attempts: 4 }]);
      case '/rest/v1/notifications': return Response.json([{ id: 'note-id', recipient: 'hippo', actor: null, kind: 'session_today', entity_id: 'session-id' }]);
      case '/rest/v1/sessions': return unavailable ? new Response(null, { status: 503 }) : Response.json([{ status: 'cancelled' }]);
      case '/rest/v1/notification_outbox': patches.push(JSON.parse(options.body)); return new Response(null, { status: 204 });
      default: throw new Error(`Unexpected request: ${url}`);
    }
  });
  assert.equal((await handler(request())).status, 200);
  assert.equal(patches[0].delivered_at, undefined);
  assert.match(patches[0].last_error, /503/);
  assert.ok(Date.parse(patches[0].next_attempt) > Date.now());
  unavailable = false;
  assert.equal((await handler(request())).status, 200);
  assert.ok(patches[1].delivered_at);
  assert.equal(patches[1].last_error, null);
  assert.equal(pushes, 0);
});

test('other pushes keep the Mat Monkey title and sound', async t => {
  let payload;
  t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
    const { hostname, pathname } = new URL(url);
    if (pathname === '/rest/v1/session_media_deletions') return Response.json([]);
    if (hostname === 'api.sandbox.push.apple.com') { payload = JSON.parse(options.body); return new Response(null, { status: 200 }); }
    switch (pathname) {
      case '/rest/v1/rpc/claim_notifications': return Response.json([{ id: 'note-id', attempts: 0 }]);
      case '/rest/v1/notifications': return Response.json([{ id: 'note-id', recipient: 'hippo', actor: 'sarah', kind: 'like', entity_id: 'post-id', title: null, message: 'liked your memory' }]);
      case '/rest/v1/account_settings': return Response.json([{ push_enabled: true }]);
      case '/rest/v1/device_tokens': return Response.json([{ token: 'device-token', environment: 'sandbox' }]);
      case '/rest/v1/notification_deliveries': return options.method === 'POST' ? new Response(null, { status: 201 }) : Response.json([]);
      case '/rest/v1/profiles': return Response.json([{ name: 'Sarah' }]);
      case '/rest/v1/notification_outbox': return new Response(null, { status: 204 });
      default: throw new Error(`Unexpected request: ${url}`);
    }
  });
  assert.equal((await handler(request())).status, 200);
  assert.equal(payload.aps.alert.title, 'Mat Monkey');
  assert.equal(payload.aps.sound, 'default');
  assert.equal(payload.aps['interruption-level'], undefined);
});

test('Android session-day reminders use a quiet channel and normal delivery priority', async t => {
  const state = mixedMock(t, {kind:'session_today'});
  assert.equal((await handler(request())).status,200);
  assert.equal(state.payload.message.android.notification.channel_id,'session_reminders');
  assert.equal(state.payload.message.android.priority,'NORMAL');
});
for (const status of ['live', 'archived', null]) {
  test(`open mat near you ${status === 'live' ? 'arrives quietly with its own title' : `is skipped when the open mat is ${status ?? 'gone'}`}`, async t => {
    let payload, completed = false;
    t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
      const { hostname, pathname, searchParams } = new URL(url);
      if (pathname === '/rest/v1/session_media_deletions') return Response.json([]);
      if (hostname === 'api.sandbox.push.apple.com') { payload = JSON.parse(options.body); return new Response(null, { status: 200 }); }
      switch (pathname) {
        case '/rest/v1/rpc/claim_notifications': return Response.json([{ id: 'note-id', attempts: 0 }]);
        case '/rest/v1/notifications': return Response.json([{ id: 'note-id', recipient: 'hippo', actor: null, kind: 'open_mat_nearby', entity_id: 'mat-id',
          title: 'New open mat near you', message: 'Saturday open mat at Rogue Jiu-Jitsu · Every Saturday, 11:00 AM' }]);
        case '/rest/v1/open_mats':
          assert.equal(searchParams.get('id'), 'eq.mat-id');
          return Response.json(status ? [{ status }] : []);
        case '/rest/v1/account_settings': return Response.json([{ push_enabled: true }]);
        case '/rest/v1/device_tokens': return Response.json([{ token: 'device-token', environment: 'sandbox' }]);
        case '/rest/v1/notification_deliveries': return options.method === 'POST' ? new Response(null, {status:201}) : Response.json([]);
        case '/rest/v1/notification_outbox': completed = true; return new Response(null, { status: 204 });
        default: throw new Error(`Unexpected request: ${url}`);
      }
    });
    assert.equal((await handler(request())).status, 200);
    assert.ok(completed);
    if (status === 'live') {
      assert.deepEqual(payload.aps.alert, { title: 'New open mat near you', body: 'Saturday open mat at Rogue Jiu-Jitsu · Every Saturday, 11:00 AM' });
      assert.equal(payload.aps['interruption-level'], 'passive');
      assert.equal(payload.aps.sound, undefined);
      assert.equal(payload.kind, 'open_mat_nearby');
      assert.equal(payload.entity_id, 'mat-id');
    } else {
      assert.equal(payload, undefined);
    }
  });
}

for (const matStatus of ['live', 'archived', null]) {
  test(`Android open mat push respects current status ${matStatus}`, async t => {
    const state = mixedMock(t, { kind:'open_mat_nearby', matStatus });
    assert.equal((await handler(request())).status,200);
    if (matStatus === 'live') {
      assert.equal(state.payload.message.android.priority,'NORMAL');
      assert.equal(state.payload.message.android.notification.channel_id,'session_reminders');
      assert.equal(state.payload.message.data.entity_id,'session-id');
    } else { assert.equal(state.fcm,0); assert.equal(state.apns,0); }
  });
}

for (const failure of ['none', 'storage', 'network', 'acknowledgement']) {
  test(`deleted session media cleanup retries safely: ${failure}`, async t => {
    let storageCalls = 0, ackCalls = 0;
    const keys = ['host/session/photo.jpg', 'guest/session/video.mp4'];
    t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
      const { pathname } = new URL(url);
      if (pathname === '/rest/v1/session_media_deletions') {
        if (options.method !== 'DELETE') return Response.json(keys.map(object_key => ({ object_key })));
        ackCalls++;
        if (failure === 'acknowledgement') return new Response(null, { status: 503 });
        return new Response(null, { status: 204 });
      }
      if (pathname === '/storage/v1/object/session-photos') {
        assert.equal(options.method, 'DELETE');
        assert.equal(options.headers.authorization, `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`);
        assert.deepEqual(JSON.parse(options.body), { prefixes: [keys[storageCalls++]] });
        if (failure === 'network') throw new Error('offline');
        return Response.json({}, { status: failure === 'storage' ? 503 : 200 });
      }
      if (pathname === '/rest/v1/rpc/claim_notifications') return Response.json([]);
      throw new Error(`Unexpected request: ${url}`);
    });
    assert.equal((await handler(request())).status, 200);
    assert.equal(storageCalls, 2);
    assert.equal(ackCalls, ['none', 'acknowledgement'].includes(failure) ? 2 : 0);
  });
}

test('a session deleted after claiming its notification produces no push', async t => {
  t.mock.method(globalThis, 'fetch', async url => {
    const { pathname } = new URL(url);
    if (pathname === '/rest/v1/session_media_deletions') return Response.json([]);
    if (pathname === '/rest/v1/rpc/claim_notifications') return Response.json([{ id: 'deleted-note' }]);
    if (pathname === '/rest/v1/notifications') return Response.json([]);
    throw new Error(`Unexpected request: ${url}`);
  });
  assert.equal((await handler(request())).status, 200);
});
