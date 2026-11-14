-- A profile is created only after onboarding has confirmed the member's phone.
-- Make that confirmed number discoverable by default while keeping the existing
-- Account toggle available as an explicit opt-out.
create function private.enable_contact_discovery_for_new_profile() returns trigger
language plpgsql security definer set search_path='' as $$
declare phone text;
begin
 phone:=private.confirmed_phone(new.id);
 if phone is not null then
  insert into private.phone_discovery(user_id,phone_hash)
  values(new.id,private.phone_digest(phone))
  on conflict(user_id) do update
  set phone_hash=excluded.phone_hash,updated_at=now();
 end if;
 return new;
end $$;
revoke all on function private.enable_contact_discovery_for_new_profile() from public,anon,authenticated;

drop trigger if exists profile_enable_contact_discovery on public.profiles;
create trigger profile_enable_contact_discovery
after insert on public.profiles for each row
execute function private.enable_contact_discovery_for_new_profile();
