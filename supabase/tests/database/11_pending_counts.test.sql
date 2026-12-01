-- Sprint 5: the map shows how many captures are waiting on each monument.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'p1@test.dev', '{"display_name":"Player One"}'),
  ('00000000-0000-0000-0000-0000000000a2', 'p2@test.dev', '{"display_name":"Player Two"}'),
  ('00000000-0000-0000-0000-0000000000a3', 'p3@test.dev', '{"display_name":"Player Three"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'mod@test.dev', '{"display_name":"Mod"}');
update public.profiles set role = 'moderator' where id = '00000000-0000-0000-0000-0000000000d1';

create function pg_temp.as_user(uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
$$;
grant execute on function pg_temp.as_user(text) to authenticated;

-- Bethesda: two pending, one in progress, one rejected. Liberty: one pending.
insert into public.captures (id, monument_id, player_id, status, reported_latitude, reported_longitude,
                             reported_accuracy_m, distance_m, photo_path, started_at, submitted_at)
values
  ('00000000-0000-0000-0000-00000000c001', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000a1', 'pending', 40.7744, -73.9703, 8, 12, 'a1/c001.jpg', now() - interval '9 minutes', now() - interval '8 minutes'),
  ('00000000-0000-0000-0000-00000000c002', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000a2', 'pending', 40.7744, -73.9703, 8, 12, 'a2/c002.jpg', now() - interval '7 minutes', now() - interval '6 minutes'),
  ('00000000-0000-0000-0000-00000000c003', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000a3', 'rejected', 40.7744, -73.9703, 8, 12, 'a3/c003.jpg', now() - interval '5 minutes', now() - interval '4 minutes'),
  ('00000000-0000-0000-0000-00000000c004', (select id from public.monuments where slug = 'liberty'),
   '00000000-0000-0000-0000-0000000000a1', 'pending', 40.6892, -74.0445, 8, 30, 'a1/c004.jpg', now() - interval '3 minutes', now() - interval '2 minutes');
insert into public.captures (id, monument_id, player_id, status, reported_latitude, reported_longitude,
                             reported_accuracy_m, distance_m, started_at)
values ('00000000-0000-0000-0000-00000000c005', (select id from public.monuments where slug = 'bethesda'),
        '00000000-0000-0000-0000-0000000000a3', 'in_progress', 40.7744, -73.9703, 8, 12, now());
insert into public.capture_reviews (capture_id, monument_id, moderator_id, decision, reason)
values ('00000000-0000-0000-0000-00000000c003', (select id from public.monuments where slug = 'bethesda'),
        '00000000-0000-0000-0000-0000000000d1', 'rejected', 'Blurry photo');

create function pg_temp.count_for(slug text) returns int language sql as $$
  select (x ->> 'pending_count')::int from jsonb_array_elements(public.get_map() -> 'monuments') x where x ->> 'slug' = count_for.slug
$$;
grant execute on function pg_temp.count_for(text) to authenticated;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
set local role authenticated;
select is(pg_temp.count_for('bethesda'), 2, 'a player sees how many captures are waiting on a monument (pending only)');
select is(pg_temp.count_for('liberty'), 1, '...per monument');
select is(pg_temp.count_for('obelisk'), 0, 'a monument with nothing waiting shows 0');
select ok((select bool_and(x ? 'pending_count') from jsonb_array_elements(public.get_map() -> 'monuments') x),
  'every monument carries a count');
select ok(not (public.get_map()::text like '%a1/c001%' or public.get_map()::text like '%00000000-0000-0000-0000-0000000000a1%'),
  'the map exposes only the count, not who is waiting');
reset role;

-- Approving one Bethesda capture rejects the other; the count drops to 0.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select is(public.decide_capture('00000000-0000-0000-0000-00000000c001', 'approved') ->> 'ok', 'true', 'a moderator approves one');
select is(pg_temp.count_for('bethesda'), 0, '...and nothing is left waiting on Bethesda');
reset role;

select * from finish();
rollback;
