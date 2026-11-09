-- Suggested follows on Activity: people who list the same home gym as you.
--
-- Activity's "Train with people you know" card mixes three sources: contacts found
-- by Roll call (device side), people who train with your training partners (the
-- snapshot's circle) and, from this function, gym mates. Gyms are free text, so they
-- match case-insensitively with runs of spaces collapsed. A gym mate is outside your
-- circle, so this returns only what Roll call and username search already show
-- (name, @username, belt, stripes, gym, monkey) and never widens profile RLS, name
-- search or the circle. Follow uses the explicit username follow, like scanning a
-- code, so anyone without a username is skipped. Yourself, people you're already
-- connected to and blocks in either direction never appear. At most 20, ordered
-- by name, then id.
create schema if not exists private;
revoke all on schema private from public,anon;
grant usage on schema private to authenticated;

create function private.gym_key(gym text) returns text
language sql immutable parallel safe set search_path='' as $$
 select nullif(lower(regexp_replace(btrim(coalesce(gym,'')),'\s+',' ','g')),'')
$$;
revoke all on function private.gym_key(text) from public,anon;
grant execute on function private.gym_key(text) to authenticated;

create index profiles_gym_key on public.profiles(private.gym_key(gym)) where private.gym_key(gym) is not null;

create function private.gym_mates() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid := auth.uid(); home text; result jsonb;
begin
 if actor is null then return '[]'::jsonb; end if;
 select private.gym_key(p.gym) into home from public.profiles p where p.id=actor;
 if home is null then return '[]'::jsonb; end if;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.name,m.id),'[]'::jsonb) into result from (
  select p.id,p.name,p.username,p.belt,p.stripes,p.gym,p.monkey,p.monkey_extras
  from public.profiles p
  where private.gym_key(p.gym)=home
  and p.id<>actor
  and coalesce(p.username,'')<>''
  and not public.blocked(actor,p.id)
  and not public.are_friends(actor,p.id)
  and not exists(select 1 from public.follows f where f.follower=actor and f.followee=p.id)
  order by p.name,p.id limit 20
 ) m;
 return result;
end $$;
revoke all on function private.gym_mates() from public,anon,authenticated;
grant execute on function private.gym_mates() to authenticated;

-- The public entry point runs as the caller and only forwards to the helper.
create function public.gym_mates() returns jsonb
language sql stable security invoker set search_path='' as $$ select private.gym_mates() $$;
revoke all on function public.gym_mates() from public,anon,authenticated;
grant execute on function public.gym_mates() to authenticated;
