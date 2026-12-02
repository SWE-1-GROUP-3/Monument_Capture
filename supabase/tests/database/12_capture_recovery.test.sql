begin;
create extension if not exists pgtap with schema extensions;
select no_plan();
select is((select file_size_limit from storage.buckets where id='capture-photos'),5242880::bigint,'Storage service enforces 5 MB bucket limit');
select is((select allowed_mime_types from storage.buckets where id='capture-photos'),array['image/jpeg'],'Storage service permits only JPEG');
insert into auth.users (id,email) values
 ('00000000-0000-0000-0000-00000000b101','recovery@test.dev'),
 ('00000000-0000-0000-0000-00000000b102','other-recovery@test.dev'),
 ('00000000-0000-0000-0000-00000000b103','mod-recovery@test.dev');
update public.profiles set role='moderator' where id='00000000-0000-0000-0000-00000000b103';
insert into public.captures (id,monument_id,player_id,reported_latitude,reported_longitude,reported_accuracy_m,distance_m,started_at)
select '00000000-0000-0000-0000-00000000b201', id, '00000000-0000-0000-0000-00000000b101',latitude,longitude,8,0,now()-interval '3 days'
from public.monuments where slug='bethesda';
insert into storage.objects(bucket_id,name) values
 ('capture-photos','00000000-0000-0000-0000-00000000b101/00000000-0000-0000-0000-00000000b201.jpg');
create function pg_temp.send(lat float8 default 40.7744, lng float8 default -73.9703,
 accuracy float8 default 8, at_time timestamptz default clock_timestamp()) returns jsonb language sql as $$
 select public.submit_capture('00000000-0000-0000-0000-00000000b201',lat,lng,accuracy,at_time)
$$;
grant execute on function pg_temp.send(float8,float8,float8,timestamptz) to authenticated;
select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-00000000b101","role":"authenticated"}',true);
set local role authenticated;
select is(public.submit_capture('00000000-0000-0000-0000-00000000b201')->>'code','gps_required','old signature cannot bypass GPS');
select is(pg_temp.send(at_time=>now()-interval '11 minutes')->>'code','stale_position','stale GPS rejected using existing setting');
select is(pg_temp.send(at_time=>now()+interval '1 hour')->>'code','stale_position','future GPS rejected');
select is(pg_temp.send(at_time=>null)->>'code','stale_position','missing timestamp rejected');
select is(pg_temp.send(lat=>91)->>'code','bad_position','invalid coordinate rejected');
select is(pg_temp.send(accuracy=>'NaN'::float8)->>'code','bad_position','invalid accuracy rejected');
select is(pg_temp.send(accuracy=>120)->>'code','inaccurate','poor accuracy rejected');
select is(pg_temp.send(lat=>40.7)->>'code','too_far','distance recalculated on submission');
reset role;
update public.monuments set active=false where slug='bethesda';
set local role authenticated;
select is(pg_temp.send()->>'code','monument_unavailable','deactivated monument rejected');
reset role;
update public.monuments set active=true where slug='bethesda';
insert into public.captures(id,monument_id,player_id,status,reported_latitude,reported_longitude,reported_accuracy_m,distance_m,photo_path,submitted_at)
select '00000000-0000-0000-0000-00000000b202',id,'00000000-0000-0000-0000-00000000b102','approved',latitude,longitude,8,0,'fixture',now()
from public.monuments where slug='bethesda';
insert into public.capture_reviews(capture_id,monument_id,moderator_id,decision,locked_until)
select '00000000-0000-0000-0000-00000000b202',id,'00000000-0000-0000-0000-00000000b103','approved',now()+interval '1 hour'
from public.monuments where slug='bethesda';
set local role authenticated;
select is(pg_temp.send()->>'code','held','new hold blocks submission');
reset role;
delete from public.capture_reviews where capture_id='00000000-0000-0000-0000-00000000b202';
delete from public.captures where id='00000000-0000-0000-0000-00000000b202';
insert into public.captures(id,monument_id,player_id,status,reported_latitude,reported_longitude,reported_accuracy_m,distance_m,photo_path,submitted_at)
select '00000000-0000-0000-0000-00000000b203',id,'00000000-0000-0000-0000-00000000b101','pending',latitude,longitude,8,0,'fixture',now()
from public.monuments where slug='bethesda';
set local role authenticated;
select is(pg_temp.send()->>'code','already_pending','conflicting pending capture rejected');
reset role;
delete from public.captures where id='00000000-0000-0000-0000-00000000b203';
select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-00000000b102","role":"authenticated"}',true);
set local role authenticated;
select is(pg_temp.send()->>'code','not_found','another account cannot submit this draft');
reset role;
select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-00000000b101","role":"authenticated"}',true);
set local role authenticated;
select is(public.start_capture((select id from public.monuments where slug='bethesda'),40.7744,-73.9703,8)->'capture'->>'id','00000000-0000-0000-0000-00000000b201','start retry returns the original unfinished capture');
select is((select count(*)::int from public.captures where status='in_progress'),1,'start retry creates no duplicate draft');
select is(pg_temp.send()->>'ok','true','three-day-old unfinished draft submits with fresh GPS');
select is(pg_temp.send()->>'ok','true','retry after lost response is idempotent');
select is((select count(*)::int from public.captures where status='pending'),1,'one pending row after retries');
reset role;
select is(has_function_privilege('anon','public.submit_capture(uuid,double precision,double precision,double precision,timestamp with time zone)','execute'),false,'anonymous cannot submit');
select set_config('request.jwt.claims','',true);
select throws_ok($$select pg_temp.send()$$,'42501',null,'missing identity rejected');
select * from finish();
rollback;
