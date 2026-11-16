-- Unblocking removes only the caller's block; it never silently recreates a friendship.
do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='block_user' then$a$;
 branch text := $b$ elsif operation='unblock_user' then
 target:=(payload->>'user_id')::uuid;
 delete from public.blocks where blocks.actor=actor and blocks.target=target;
$b$;
begin
 if strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 then raise exception 'Block command changed; review unblock migration'; end if;
 execute replace(definition,anchor,branch||anchor);
end $migration$;

-- The caller needs a minimal list even though blocked profiles are hidden by normal RLS.
create function public.blocked_people() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name) order by p.name,p.id),'[]'::jsonb)
 from public.blocks b join public.profiles p on p.id=b.target
 where auth.uid() is not null and b.actor=auth.uid();
$$;
revoke all on function public.blocked_people() from public,anon,authenticated;
grant execute on function public.blocked_people() to authenticated;
