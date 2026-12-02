-- Sprint 5: moderator-only approved-visit report, New York dates and zero rows.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'p1@test.dev', '{"display_name":"Player One"}'),
  ('00000000-0000-0000-0000-0000000000d1', 'mod@test.dev', '{"display_name":"Mod"}');
update public.profiles set role = 'moderator' where id = '00000000-0000-0000-0000-0000000000d1';

create function pg_temp.as_user(uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
$$;
grant execute on function pg_temp.as_user(text) to authenticated;

-- The first submission is Mar 7 in New York; the next two are Mar 8, across
-- the spring-forward boundary. Repeated approved visits must both be counted.
insert into public.captures (id, monument_id, player_id, status, reported_latitude, reported_longitude,
                             reported_accuracy_m, distance_m, photo_path, started_at, submitted_at)
values
  ('00000000-0000-0000-0000-00000000c001', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000a1', 'approved', 40.7744, -73.9703, 8, 10, 'p1/c1.jpg',
   '2026-03-08 04:20:00+00', '2026-03-08 04:30:00+00'),
  ('00000000-0000-0000-0000-00000000c002', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000a1', 'approved', 40.7744, -73.9703, 8, 10, 'p1/c2.jpg',
   '2026-03-08 07:20:00+00', '2026-03-08 07:30:00+00'),
  ('00000000-0000-0000-0000-00000000c003', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000a1', 'approved', 40.7744, -73.9703, 8, 10, 'p1/c3.jpg',
   '2026-03-08 09:20:00+00', '2026-03-08 09:30:00+00');

insert into public.capture_reviews (capture_id, monument_id, moderator_id, decision, reviewed_at, locked_until)
values
  ('00000000-0000-0000-0000-00000000c001', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000d1', 'approved', '2026-03-08 04:40:00+00', '2026-03-08 05:40:00+00'),
  ('00000000-0000-0000-0000-00000000c002', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000d1', 'approved', '2026-03-08 07:40:00+00', '2026-03-08 08:40:00+00'),
  ('00000000-0000-0000-0000-00000000c003', (select id from public.monuments where slug = 'bethesda'),
   '00000000-0000-0000-0000-0000000000d1', 'approved', '2026-03-08 09:40:00+00', '2026-03-08 10:40:00+00');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
select is(public.get_approved_visit_report(null, '2026-03-08', '2026-03-08') ->> 'code', 'not_a_moderator',
  'players cannot read the moderator report');
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
create temp table report as select public.get_approved_visit_report(null, '2026-03-08', '2026-03-08') as r;
select is((select r ->> 'ok' from report), 'true', 'a moderator can run the report');
select is((select r ->> 'timezone' from report), 'America/New_York', 'the report names its calendar timezone');
select is((select (x ->> 'approved_count')::int from report, jsonb_array_elements(r -> 'rows') x
           where x ->> 'monument_name' = 'Bethesda Fountain'), 2, 'both Mar 8 repeat visits count');
select is((select (x ->> 'approved_count')::int from report, jsonb_array_elements(r -> 'rows') x
           where x ->> 'monument_name' = 'Statue of Liberty'), 0, 'monuments with no visits are present with zero');

create temp table selected as
  select public.get_approved_visit_report((select id from public.monuments where slug = 'bethesda'), '2026-03-07', '2026-03-07') as r;
select is(jsonb_array_length((select r -> 'rows' from selected)), 1, 'a monument filter returns one row');
select is((select (r -> 'rows' -> 0 ->> 'approved_count')::int from selected), 1, 'the pre-DST-midnight visit is Mar 7 in New York');
select is(public.get_approved_visit_report(null, '2026-03-09', '2026-03-08') ->> 'code', 'bad_date_range', 'backwards dates are refused');
select is(public.get_approved_visit_report(gen_random_uuid(), '2026-03-08', '2026-03-08') ->> 'code', 'monument_not_found', 'unknown monument is refused');
reset role;

select is(has_function_privilege('anon', 'public.get_approved_visit_report(uuid,date,date)', 'execute'), false,
  'signed-out visitors cannot call the report');

select * from finish();
rollback;
