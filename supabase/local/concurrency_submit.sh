#!/usr/bin/env bash
# LOCAL disposable monument_test ONLY. Concurrent retries must share one pending row.
set -euo pipefail
db="${1:-monument_test}"
n="${N:-12}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
psql_db=(psql -X -q -v ON_ERROR_STOP=1 -d "$db")
"${psql_db[@]}" <<'SQL'
delete from public.capture_reviews;
delete from public.captures;
insert into auth.users(id,email) values ('00000000-0000-0000-0000-00000000cc01','submit-race@test.dev');
insert into public.captures(id,monument_id,player_id,reported_latitude,reported_longitude,reported_accuracy_m,distance_m)
select '00000000-0000-0000-0000-00000000cc02',id,'00000000-0000-0000-0000-00000000cc01',latitude,longitude,8,0
from public.monuments where slug='bethesda';
insert into storage.objects(bucket_id,name) values ('capture-photos','00000000-0000-0000-0000-00000000cc01/00000000-0000-0000-0000-00000000cc02.jpg');
SQL
start_at="$("${psql_db[@]}" -Atc "select (clock_timestamp()+interval '2 seconds')::text")"
for ((i=0;i<n;i++)); do
  (
    psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" >"$tmp/out.$i" 2>&1 <<SQL || true
select pg_sleep_until('$start_at');
begin;
select set_config('request.jwt.claims','{"sub":"00000000-0000-0000-0000-00000000cc01","role":"authenticated"}',true);
set local role authenticated;
select public.submit_capture('00000000-0000-0000-0000-00000000cc02',40.7744,-73.9703,8,clock_timestamp());
commit;
SQL
  ) &
done
wait
ok=0
for f in "$tmp"/out.*; do
  if grep -q '"ok": true' "$f" && ! grep -q ERROR "$f"; then ok=$((ok+1)); fi
done
pending="$("${psql_db[@]}" -Atc "select count(*) from public.captures where player_id='00000000-0000-0000-0000-00000000cc01' and status='pending'")"
if [[ "$ok" != "$n" || "$pending" != 1 ]]; then cat "$tmp"/out.*; exit 1; fi
echo "PASS: $ok concurrent submission retries, exactly $pending pending row, no errors"
"${psql_db[@]}" <<'SQL'
delete from storage.objects where name='00000000-0000-0000-0000-00000000cc01/00000000-0000-0000-0000-00000000cc02.jpg';
delete from public.captures where player_id='00000000-0000-0000-0000-00000000cc01';
delete from auth.users where id='00000000-0000-0000-0000-00000000cc01';
SQL
