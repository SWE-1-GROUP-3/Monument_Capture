-- Sprint 5: cumulative hold-time leaderboard.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'p1@test.dev', '{"display_name":"Player One"}'),
  ('00000000-0000-0000-0000-0000000000a2', 'p2@test.dev', '{"display_name":"Player Two"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'mod@test.dev', '{"display_name":"Mod"}');
update public.profiles set role = 'moderator' where id = '00000000-0000-0000-0000-0000000000d1';

create function pg_temp.as_user(uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
$$;
grant execute on function pg_temp.as_user(text) to authenticated;

-- Player One has two completed one-hour holds. Player Two has one active hold
-- that started about 30 minutes ago; the query must cap it at its own as_of.
insert into public.captures (id, monument_id, player_id, status, reported_latitude, reported_longitude,
                             reported_accuracy_m, distance_m, photo_path, started_at, submitted_at)
values
  ('00000000-0000-0000-0000-00000000c101', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000a1', 'approved', 40.7744, -73.9703, 8, 10, 'p1/c101.jpg', now() - interval '5 hours', now() - interval '5 hours'),
  ('00000000-0000-0000-0000-00000000c102', (select id from public.monuments where slug = 'liberty'),
   '00000000-0000-0000-0000-0000000000a1', 'approved', 40.6892, -74.0445, 8, 10, 'p1/c102.jpg', now() - interval '3 hours', now() - interval '3 hours'),
  ('00000000-0000-0000-0000-00000000c103', (select id from public.monuments where slug = 'obelisk'),
   '00000000-0000-0000-0000-0000000000a2', 'approved', 40.7796, -73.9654, 8, 10, 'p2/c103.jpg', now() - interval '31 minutes', now() - interval '31 minutes');

insert into public.capture_reviews (capture_id, monument_id, moderator_id, decision, reviewed_at, locked_until)
values
  ('00000000-0000-0000-0000-00000000c101', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000d1', 'approved', now() - interval '4 hours', now() - interval '3 hours'),
  ('00000000-0000-0000-0000-00000000c102', (select id from public.monuments where slug = 'liberty'),
   '00000000-0000-0000-0000-0000000000d1', 'approved', now() - interval '2 hours', now() - interval '1 hour'),
  ('00000000-0000-0000-0000-00000000c103', (select id from public.monuments where slug = 'obelisk'),
   '00000000-0000-0000-0000-0000000000d1', 'approved', now() - interval '30 minutes', now() + interval '30 minutes');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
create temp table board as select public.get_hold_time_leaderboard() as r;
select is((select r ->> 'ok' from board), 'true', 'an authenticated player can view the leaderboard');
select is((select r -> 'entries' -> 0 ->> 'display_name' from board), 'Player One', 'the longest cumulative holder ranks first');
select is((select (r -> 'entries' -> 0 ->> 'rank')::int from board), 1, 'rank starts at one');
select is((select (r -> 'entries' -> 0 ->> 'total_hold_seconds')::int from board), 7200, 'completed holds contribute their full duration');
select ok((select (r -> 'entries' -> 1 ->> 'total_hold_seconds')::int between 1798 and 1801 from board),
  'an active hold contributes only through the database as_of');
select ok((select jsonb_array_length(r -> 'entries') <= 10 from board), 'at most ten players are returned');
reset role;

select is(has_function_privilege('anon', 'public.get_hold_time_leaderboard()', 'execute'), false,
  'signed-out visitors cannot call the leaderboard');

select * from finish();
rollback;
