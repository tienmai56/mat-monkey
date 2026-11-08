-- Roll call: find training partners among your phone's contacts.
--
-- Only members who confirmed a phone number through Supabase Auth (phone_change
-- OTP) and kept "Let people with my number find me" on can be matched. Their
-- number is kept only as a keyed hash. Numbers uploaded for matching are hashed
-- in memory, compared, and never stored. Matching widens nothing else: profile
-- RLS, circle suggestions and name search are unchanged, and a match carries no
-- connection until the member taps Follow.
create schema if not exists private;
revoke all on schema private from public,anon;
grant usage on schema private to authenticated;

-- One server-side key, so a leaked hash table can't be reversed by hashing every
-- possible phone number without it.
create table private.contact_key(
 id boolean primary key default true check(id),
 secret bytea not null default extensions.gen_random_bytes(32)
);
insert into private.contact_key default values;
revoke all on private.contact_key from public,anon,authenticated;

create table private.phone_discovery(
 user_id uuid primary key references public.profiles(id) on delete cascade,
 phone_hash bytea not null,
 updated_at timestamptz not null default now()
);
create index phone_discovery_hash on private.phone_discovery(phone_hash);
revoke all on private.phone_discovery from public,anon,authenticated;

-- Each check is logged by size only (never the numbers) to bound enumeration.
create table private.contact_match_log(
 user_id uuid not null references public.profiles(id) on delete cascade,
 checked_at timestamptz not null default now(),
 numbers integer not null check(numbers between 0 and 1000)
);
create index contact_match_log_recent on private.contact_match_log(user_id,checked_at);
revoke all on private.contact_match_log from public,anon,authenticated;

-- E.164 only: "+", a non-zero country code digit, 7–15 digits in all.
create function private.phone_digest(phone text) returns bytea
language sql stable security definer set search_path='' as $$
 select extensions.hmac(convert_to(phone,'UTF8'),(select secret from private.contact_key),'sha256')
 where phone ~ '^\+[1-9][0-9]{6,14}$'
$$;
revoke all on function private.phone_digest(text) from public,anon,authenticated;

-- Supabase Auth stores confirmed numbers without the leading "+".
create function private.confirmed_phone(person uuid) returns text
language sql stable security definer set search_path='' as $$
 select '+'||ltrim(u.phone,'+') from auth.users u
 where u.id=person and u.phone_confirmed_at is not null and coalesce(ltrim(u.phone,'+'),'')<>''
$$;
revoke all on function private.confirmed_phone(uuid) from public,anon,authenticated;

create function private.contact_discovery() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid := auth.uid(); phone text; findable boolean;
begin
 if actor is null or not exists(select 1 from public.profiles where id=actor) then
  raise exception 'Profile required';
 end if;
 phone:=private.confirmed_phone(actor);
 -- A hash for an older number no longer counts once the confirmed number changes.
 findable:=phone is not null and exists(select 1 from private.phone_discovery d
  where d.user_id=actor and d.phone_hash=private.phone_digest(phone));
 return jsonb_build_object('phone_confirmed',phone is not null,
  'phone_hint',case when phone is null then null else right(phone,4) end,
  'discoverable',findable);
end $$;
revoke all on function private.contact_discovery() from public,anon,authenticated;
grant execute on function private.contact_discovery() to authenticated;

create function private.set_contact_discovery(enabled boolean) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare actor uuid := auth.uid(); phone text;
begin
 if actor is null or not exists(select 1 from public.profiles where id=actor) then
  raise exception 'Profile required';
 end if;
 if coalesce(enabled,false) then
  phone:=private.confirmed_phone(actor);
  if phone is null or private.phone_digest(phone) is null then
   raise exception 'Confirm your number first';
  end if;
  insert into private.phone_discovery(user_id,phone_hash) values(actor,private.phone_digest(phone))
  on conflict(user_id) do update set phone_hash=excluded.phone_hash,updated_at=now();
 else
  delete from private.phone_discovery where user_id=actor;
 end if;
 return private.contact_discovery();
end $$;
revoke all on function private.set_contact_discovery(boolean) from public,anon,authenticated;
grant execute on function private.set_contact_discovery(boolean) to authenticated;

create function private.match_contacts(phones text[]) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare actor uuid := auth.uid(); total integer := coalesce(cardinality(phones),0); result jsonb;
begin
 if actor is null or not exists(select 1 from public.profiles where id=actor) then
  raise exception 'Profile required';
 end if;
 if total>1000 then raise exception 'Check up to 1000 numbers at a time'; end if;
 -- Serialize one member's checks so parallel calls can't slip past the daily limit.
 perform pg_advisory_xact_lock(hashtextextended('contact_match:'||actor::text,0));
 if coalesce((select sum(numbers) from private.contact_match_log
  where user_id=actor and checked_at>now()-interval '1 day'),0)+total>5000 then
  raise exception 'That''s a lot of contacts for one day. Try again tomorrow';
 end if;
 insert into private.contact_match_log(user_id,numbers) values(actor,total);
 delete from private.contact_match_log where checked_at<now()-interval '2 days';

 with wanted as (
  select distinct on (h) phone,h from (
   select btrim(p) phone,private.phone_digest(btrim(p)) h from unnest(phones) p
  ) x where h is not null order by h,phone
 ), found as (
  select w.phone,p.id,p.name,p.username,p.belt,p.stripes,p.gym,p.monkey,p.monkey_extras
  from wanted w
  join private.phone_discovery d on d.phone_hash=w.h
  join public.profiles p on p.id=d.user_id
  -- The stored hash must still match the member's current confirmed number.
  where d.phone_hash=private.phone_digest(private.confirmed_phone(d.user_id))
  and p.id<>actor and not public.blocked(actor,p.id)
 )
 select coalesce(jsonb_agg(to_jsonb(f) order by f.name,f.id),'[]'::jsonb) into result from found f;
 return result;
end $$;
revoke all on function private.match_contacts(text[]) from public,anon,authenticated;
grant execute on function private.match_contacts(text[]) to authenticated;

-- Public entry points run as the caller and only forward to the helpers.
create function public.contact_discovery() returns jsonb
language sql stable security invoker set search_path='' as $$ select private.contact_discovery() $$;
create function public.set_contact_discovery(enabled boolean) returns jsonb
language sql volatile security invoker set search_path='' as $$ select private.set_contact_discovery(enabled) $$;
create function public.match_contacts(phones text[]) returns jsonb
language sql volatile security invoker set search_path='' as $$ select private.match_contacts(phones) $$;
revoke all on function public.contact_discovery() from public,anon,authenticated;
revoke all on function public.set_contact_discovery(boolean) from public,anon,authenticated;
revoke all on function public.match_contacts(text[]) from public,anon,authenticated;
grant execute on function public.contact_discovery() to authenticated;
grant execute on function public.set_contact_discovery(boolean) to authenticated;
grant execute on function public.match_contacts(text[]) to authenticated;

-- Make the new RPC signatures visible to PostgREST as soon as this commits.
notify pgrst, 'reload schema';
