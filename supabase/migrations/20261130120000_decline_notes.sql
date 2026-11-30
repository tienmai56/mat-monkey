-- Declining a training invitation can carry an optional note for the organizer.
-- The organizer gets a "declined" notification with the note as its quote, and
-- sees the note beside the guest in Who's coming. Other guests never see it.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- The guest list (session_participants) is readable by every participant, so the
-- note lives in its own table that only the organizer and its author can read.
create table public.session_decline_notes (
 session_id uuid not null references public.sessions on delete cascade,
 user_id uuid not null references public.profiles on delete cascade,
 note text not null constraint session_decline_notes_length check(length(note) between 1 and 200),
 updated_at timestamptz not null default now(),
 primary key(session_id,user_id)
);
alter table public.session_decline_notes enable row level security;
create policy organizer_or_author_read on public.session_decline_notes for select to authenticated
 using(user_id=(select auth.uid()) or exists(
  select 1 from public.sessions s where s.id=session_id and s.organizer=(select auth.uid())
 ));
grant select on public.session_decline_notes to authenticated;
revoke all on public.session_decline_notes from anon;
revoke insert,update,delete,truncate,references,trigger on public.session_decline_notes from authenticated;

-- A guest who leaves the list (removed, or the invitation deleted) takes the note along.
create function private.drop_decline_note() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 delete from public.session_decline_notes where session_id=old.session_id and user_id=old.user_id;
 return old;
end $$;
revoke all on function private.drop_decline_note() from public,anon,authenticated;
create trigger session_participants_drop_decline_note after delete on public.session_participants
 for each row execute function private.drop_decline_note();

-- The note travels with the organizer's notification and its push.
alter table public.notifications add column quote text constraint notifications_quote_length check(length(quote)<=200);

-- Save (or clear) the note and tell the organizer. Runs inside set_rsvp, after the
-- participant row has been updated, so a rejected note rolls the whole RSVP back.
create function private.record_decline(s public.sessions, actor uuid, raw_note text, dedupe text) returns void
language plpgsql security definer set search_path='' as $$
declare note text := nullif(btrim(coalesce(raw_note,'')),''); n uuid;
begin
 if length(note)>200 then raise exception 'Note is too long'; end if;
 if note is null then
  delete from public.session_decline_notes where session_id=s.id and user_id=actor;
 else
  insert into public.session_decline_notes(session_id,user_id,note) values(s.id,actor,note)
  on conflict(session_id,user_id) do update set note=excluded.note,updated_at=now();
 end if;
 if s.organizer=actor or public.blocked(s.organizer,actor) then return; end if;
 insert into public.notifications(recipient,actor,kind,entity_id,message,quote,dedupe_key)
 values(s.organizer,actor,'declined',s.id,'can''t make '||s.title,note,dedupe)
 on conflict(dedupe_key) do nothing returning id into n;
 if n is not null then insert into public.notification_outbox(id) values(n); end if;
end $$;
revoke all on function private.record_decline(public.sessions,uuid,text,text) from public,anon,authenticated;

-- Extend only set_rsvp's organizer notification so every other RSVP rule
-- (recurring acceptances, link joins, attendance resets) stays as deployed.
do $migration$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 old_notice text:=$old$ perform public.emit_notification(s.organizer,actor,'joined',s.id,'responded to '||s.title,idempotency_key::text);$old$;
 new_notice text:=$new$ if payload->>'rsvp'='declined' then
 perform private.record_decline(s,actor,payload->>'note',idempotency_key::text);
 else
 -- Accepting again retires an earlier decline note.
 delete from public.session_decline_notes where session_id=s.id and user_id=actor;
 perform public.emit_notification(s.organizer,actor,'joined',s.id,'responded to '||s.title,idempotency_key::text);
 end if;$new$;
begin
 if strpos(definition,'private.record_decline')>0 then
  null;
 elsif strpos(definition,old_notice)=0 or strpos(substr(definition,strpos(definition,old_notice)+1),old_notice)>0 then
  raise exception 'RSVP command changed; review decline note migration';
 else
  execute replace(definition,old_notice,new_notice);
 end if;
end $migration$;
revoke all on function public.command(text,jsonb,uuid) from public,anon;
grant execute on function public.command(text,jsonb,uuid) to authenticated;

-- Publish notes inside the caller's RLS-scoped snapshot: organizers see their
-- guests' notes, guests see only their own.
alter function public.snapshot() rename to snapshot_before_decline_notes;
revoke all on function public.snapshot_before_decline_notes() from public,anon;
grant execute on function public.snapshot_before_decline_notes() to authenticated;
create function public.snapshot() returns jsonb
language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_decline_notes() || jsonb_build_object(
  'decline_notes',coalesce((select jsonb_agg(t) from (select session_id,user_id,note,updated_at from public.session_decline_notes) t),'[]'::jsonb)
 );
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;

commit;
