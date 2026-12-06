-- Disposable local database only. Run with psql -v size=3000 after the migrations.
\set ON_ERROR_STOP on
\if :{?size}
\else
\set size 300
\endif
\if :{?compare_legacy}
\else
\set compare_legacy true
\endif
\if :{?compare_snapshot}
\else
\set compare_snapshot :compare_legacy
\endif
begin;
set local statement_timeout='60s';
select gen_random_uuid() as reader \gset
insert into auth.users(id) values (:'reader');
insert into public.profiles(id,name) values(:'reader','Performance fixture');
create temporary table fixture_sessions as
select gen_random_uuid() as id, now()-n*interval '1 minute' as trained from generate_series(1,:size) n;
insert into public.sessions(id,organizer,title,venue,starts_at,timezone,status)
select id,:'reader','Rounds','Gym',trained,'UTC','completed' from fixture_sessions;
insert into public.session_participants(session_id,user_id,rsvp,attended) select id,:'reader','going',true from fixture_sessions;
insert into public.posts(session_id,author,title,venue,occurred_at,published_at,caption)
select id,:'reader','Rounds','Gym',trained,trained,'Six rounds' from fixture_sessions;
insert into public.post_participants(post_id,user_id) select id,:'reader' from public.posts where author=:'reader';
insert into public.post_likes(post_id,user_id) select id,:'reader' from public.posts where author=:'reader';
insert into public.comments(post_id,author,body) select p.id,:'reader','Comment '||n
from public.posts p cross join generate_series(1,6) n where p.author=:'reader';
analyze public.posts;
analyze public.comments;
analyze public.post_participants;
analyze public.post_likes;
analyze public.sessions;
analyze public.session_participants;
set local role authenticated;
select set_config('request.jwt.claim.sub',:'reader',true);
\timing on
select octet_length(public.feed_cards(null,null)::text) as card_metadata_bytes;
\if :compare_legacy
select sum(octet_length(public.post_details(p.id)::text)) + octet_length(jsonb_agg(p)::text) as legacy_page_bytes
from public.feed_page(null,null) p;
\endif
explain (analyze,buffers) select public.feed_cards(null,null);
select set_config('request.headers','{"x-matmonkey-feed":"cards-v1"}',true);
select octet_length(public.snapshot()::text) as compact_snapshot_bytes;
select octet_length(public.mobile_sync(public.snapshot()->'mobile_versions','{}'::jsonb)::text) as unchanged_sync_bytes;
\if :compare_snapshot
select set_config('request.headers','{}',true);
select octet_length(public.snapshot()::text) as legacy_snapshot_bytes;
\endif
rollback;
