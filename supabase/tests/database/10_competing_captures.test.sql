-- Sprint 5: competing captures, system rejections, inactive monuments.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'p1@test.dev', '{"display_name":"Player One"}'),
  ('00000000-0000-0000-0000-0000000000a2', 'p2@test.dev', '{"display_name":"Player Two"}'),
  ('00000000-0000-0000-0000-0000000000a3', 'p3@test.dev', '{"display_name":"Player Three"}'),
  ('00000000-0000-0000-0000-0000000000a4', 'p4@test.dev', '{"display_name":"Player Four"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'mod@test.dev', '{"display_name":"Mod"}');
update public.profiles set role = 'moderator' where id = '00000000-0000-0000-0000-0000000000d1';

create function pg_temp.as_user(uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
$$;
grant execute on function pg_temp.as_user(text) to authenticated;

create function pg_temp.m(slug text) returns uuid language sql as $$
  select id from public.monuments where monuments.slug = m.slug
$$;

-- Bethesda: three pending captures (Players One, Two, Three) and one still in
-- progress (Player Four, photo not yet submitted). Liberty: one pending (Two).
insert into public.captures (id, monument_id, player_id, status, reported_latitude, reported_longitude,
                             reported_accuracy_m, distance_m, photo_path, started_at, submitted_at)
values
  ('00000000-0000-0000-0000-00000000c001', pg_temp.m('bethesda'), '00000000-0000-0000-0000-0000000000a1',
   'pending', 40.7744, -73.9703, 8, 12, 'a1/c001.jpg', now() - interval '30 minutes', now() - interval '29 minutes'),
  ('00000000-0000-0000-0000-00000000c002', pg_temp.m('bethesda'), '00000000-0000-0000-0000-0000000000a2',
   'pending', 40.7744, -73.9703, 8, 12, 'a2/c002.jpg', now() - interval '20 minutes', now() - interval '19 minutes'),
  ('00000000-0000-0000-0000-00000000c003', pg_temp.m('bethesda'), '00000000-0000-0000-0000-0000000000a3',
   'pending', 40.7744, -73.9703, 8, 12, 'a3/c003.jpg', now() - interval '10 minutes', now() - interval '9 minutes'),
  ('00000000-0000-0000-0000-00000000c005', pg_temp.m('liberty'), '00000000-0000-0000-0000-0000000000a2',
   'pending', 40.6892, -74.0445, 8, 30, 'a2/c005.jpg', now() - interval '5 minutes', now() - interval '4 minutes');
insert into public.captures (id, monument_id, player_id, status, reported_latitude, reported_longitude,
                             reported_accuracy_m, distance_m, started_at)
values
  ('00000000-0000-0000-0000-00000000c004', pg_temp.m('bethesda'), '00000000-0000-0000-0000-0000000000a4',
   'in_progress', 40.7744, -73.9703, 8, 12, now() - interval '1 minute');

-- ---------------------------------------------------------------------------
-- Approving one capture rejects the competing pending ones
-- ---------------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
create temp table a1 as select public.decide_capture('00000000-0000-0000-0000-00000000c001', 'approved') as r;
reset role;
select is((select r ->> 'ok' from a1), 'true', 'the approval succeeds');
select is((select (r ->> 'auto_rejected')::int from a1), 2, '...and reports two competing captures rejected');

select is((select array_agg(status::text order by id) from public.captures
           where id in ('00000000-0000-0000-0000-00000000c002', '00000000-0000-0000-0000-00000000c003')),
  array['rejected', 'rejected'], 'both competing pending captures are rejected');
select is((select count(*)::int from public.capture_reviews
           where capture_id in ('00000000-0000-0000-0000-00000000c002', '00000000-0000-0000-0000-00000000c003')
             and decided_by_system and moderator_id is null and decision = 'rejected' and locked_until is null), 2,
  '...as system decisions with no moderator and no lock');
select is((select reason from public.capture_reviews where capture_id = '00000000-0000-0000-0000-00000000c002'),
  'Another player''s capture of this monument was approved first.', '...with a reason the player can read');

select is((select status::text from public.captures where id = '00000000-0000-0000-0000-00000000c005'), 'pending',
  'a pending capture of a different monument is untouched');
select is((select status::text from public.captures where id = '00000000-0000-0000-0000-00000000c004'), 'in_progress',
  'a capture still in progress (no photo yet) is untouched');
select is((select decided_by_system from public.capture_reviews where capture_id = '00000000-0000-0000-0000-00000000c001'), false,
  'the approval itself is the moderator''s decision');

-- The moderator's queue no longer offers the rejected captures.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select is((select array_agg(x ->> 'id') from jsonb_array_elements(public.get_game_state() -> 'review_queue') x
           where x ->> 'status' = 'pending'),
  array['00000000-0000-0000-0000-00000000c005'], 'the queue only has the Liberty capture left to review');

-- A second approval of a competing capture is refused as already decided.
select is(public.decide_capture('00000000-0000-0000-0000-00000000c002', 'approved') ->> 'code', 'already_decided',
  'a system-rejected capture cannot then be approved');

-- The player sees the automatic rejection in their own captures.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
create temp table mine as
  select x -> 'review' as rv from jsonb_array_elements(public.get_game_state() -> 'my_captures') x
  where x ->> 'id' = '00000000-0000-0000-0000-00000000c002';
reset role;
select is((select rv ->> 'decision' from mine), 'rejected', 'the player sees the rejection');
select is((select rv ->> 'moderator_id' from mine), null, '...with no moderator, so the app can show it as automatic');
select is((select rv ->> 'reason' from mine), 'Another player''s capture of this monument was approved first.', '...and the reason');

-- ---------------------------------------------------------------------------
-- A capture submitted after the approval still meets the hold
-- ---------------------------------------------------------------------------
update public.captures set status = 'pending', photo_path = 'a4/c004.jpg', submitted_at = now()
where id = '00000000-0000-0000-0000-00000000c004';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select is(public.decide_capture('00000000-0000-0000-0000-00000000c004', 'approved') ->> 'code', 'already_held',
  'a capture submitted after the approval is refused as already held');
reset role;

-- ---------------------------------------------------------------------------
-- A rejection does not touch competing captures
-- ---------------------------------------------------------------------------
insert into public.captures (id, monument_id, player_id, status, reported_latitude, reported_longitude,
                             reported_accuracy_m, distance_m, photo_path, started_at, submitted_at)
values
  ('00000000-0000-0000-0000-00000000c006', pg_temp.m('obelisk'), '00000000-0000-0000-0000-0000000000a1',
   'pending', 40.7795, -73.9655, 8, 12, 'a1/c006.jpg', now() - interval '3 minutes', now() - interval '2 minutes'),
  ('00000000-0000-0000-0000-00000000c007', pg_temp.m('obelisk'), '00000000-0000-0000-0000-0000000000a3',
   'pending', 40.7795, -73.9655, 8, 12, 'a3/c007.jpg', now() - interval '3 minutes', now() - interval '2 minutes');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select is(public.decide_capture('00000000-0000-0000-0000-00000000c006', 'rejected', 'Blurry photo') ->> 'ok', 'true',
  'a moderator rejects one Obelisk capture');
reset role;
select is((select status::text from public.captures where id = '00000000-0000-0000-0000-00000000c007'), 'pending',
  '...and the other Obelisk capture is still pending');

-- ---------------------------------------------------------------------------
-- Inactive monuments
-- ---------------------------------------------------------------------------
update public.monuments set active = false where slug = 'liberty';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select is(public.decide_capture('00000000-0000-0000-0000-00000000c005', 'approved') ->> 'code', 'monument_inactive',
  'a capture of a deactivated monument cannot be approved');
reset role;
select is((select status::text from public.captures where id = '00000000-0000-0000-0000-00000000c005'), 'pending',
  '...and stays pending');
select is((select count(*)::int from public.capture_reviews r where r.monument_id = pg_temp.m('liberty') and r.decision = 'approved'), 0,
  '...and no hold is created');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select is(public.decide_capture('00000000-0000-0000-0000-00000000c005', 'rejected', 'Monument closed') ->> 'ok', 'true',
  'it can still be rejected');
reset role;

-- ---------------------------------------------------------------------------
-- Table rules for system decisions
-- ---------------------------------------------------------------------------
select throws_ok($$
  insert into public.capture_reviews (capture_id, monument_id, moderator_id, decided_by_system, decision, reason)
  values ('00000000-0000-0000-0000-00000000c007', pg_temp.m('obelisk'), null, false, 'rejected', 'No one')
$$, '23514', null, 'a manual decision must name a moderator');
select throws_ok($$
  insert into public.capture_reviews (capture_id, monument_id, moderator_id, decided_by_system, decision, reason)
  values ('00000000-0000-0000-0000-00000000c007', pg_temp.m('obelisk'), '00000000-0000-0000-0000-0000000000d1', true, 'rejected', 'Both')
$$, '23514', null, 'a system decision has no moderator');
select throws_ok($$
  insert into public.capture_reviews (capture_id, monument_id, moderator_id, decided_by_system, decision, reason, locked_until)
  values ('00000000-0000-0000-0000-00000000c007', pg_temp.m('obelisk'), null, true, 'approved', '', now() + interval '1 hour')
$$, '23514', null, 'the system never approves');

select * from finish();
rollback;
