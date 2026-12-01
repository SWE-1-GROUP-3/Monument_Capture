-- Sprint 5 / migration 15: moderator-only approved-visit report (US-20).
--
-- Counts every approved capture, including repeat visits by the same player.
-- Calendar dates are interpreted in America/New_York. Converting the requested
-- date boundaries to UTC instants (rather than casting submitted_at) makes DST
-- transitions correct and lets the partial index support the range scan.

create index captures_approved_report_idx
  on public.captures (monument_id, submitted_at)
  where status = 'approved';

create function public.get_approved_visit_report(
  p_monument_id uuid default null,
  p_start_date date default null,
  p_end_date date default null
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_start date := coalesce(p_start_date, (now() at time zone 'America/New_York')::date - 29);
  v_end date := coalesce(p_end_date, (now() at time zone 'America/New_York')::date);
  v_start_at timestamptz;
  v_end_at timestamptz;
  v_rows jsonb;
begin
  if v_uid is null or not (select private.is_moderator()) then
    return jsonb_build_object('ok', false, 'code', 'not_a_moderator');
  end if;
  if v_start > v_end then
    return jsonb_build_object('ok', false, 'code', 'bad_date_range');
  end if;
  if v_end - v_start > 366 then
    return jsonb_build_object('ok', false, 'code', 'date_range_too_large');
  end if;
  if p_monument_id is not null and not exists (select 1 from public.monuments where id = p_monument_id) then
    return jsonb_build_object('ok', false, 'code', 'monument_not_found');
  end if;

  v_start_at := v_start::timestamp at time zone 'America/New_York';
  v_end_at := (v_end + 1)::timestamp at time zone 'America/New_York';

  select coalesce(jsonb_agg(jsonb_build_object(
    'monument_id', m.id,
    'monument_name', m.name,
    'active', m.active,
    'approved_count', coalesce(a.approved_count, 0)
  ) order by m.name, m.id), '[]'::jsonb)
  into v_rows
  from public.monuments m
  left join lateral (
    select count(*)::int as approved_count
    from public.captures c
    join public.capture_reviews r on r.capture_id = c.id and r.decision = 'approved'
    where c.monument_id = m.id
      and c.status = 'approved'
      and c.submitted_at >= v_start_at
      and c.submitted_at < v_end_at
  ) a on true
  where p_monument_id is null or m.id = p_monument_id;

  return jsonb_build_object(
    'ok', true,
    'timezone', 'America/New_York',
    'start_date', v_start,
    'end_date', v_end,
    'generated_at', now(),
    'rows', v_rows
  );
end $$;

revoke all on function public.get_approved_visit_report(uuid, date, date) from public, anon;
grant execute on function public.get_approved_visit_report(uuid, date, date) to authenticated;
