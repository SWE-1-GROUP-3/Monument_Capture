-- Sprint 5 / migration 16: cumulative hold-time leaderboard.
--
-- Each approved hold contributes from reviewed_at until the earlier of its
-- locked_until and the database clock. release_hold() moves locked_until to
-- the release instant, so ended-early holds are naturally counted correctly.

create function public.get_hold_time_leaderboard() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_as_of timestamptz := now();
  v_entries jsonb;
begin
  if (select auth.uid()) is null then
    return jsonb_build_object('ok', false, 'code', 'not_signed_in');
  end if;

  with totals as (
    select c.player_id,
           p.display_name,
           floor(sum(extract(epoch from greatest(
             interval '0 seconds',
             least(r.locked_until, v_as_of) - r.reviewed_at
           ))))::bigint as total_hold_seconds
    from public.capture_reviews r
    join public.captures c on c.id = r.capture_id
    join public.profiles p on p.id = c.player_id and p.role = 'player'
    where r.decision = 'approved'
    group by c.player_id, p.display_name
    having sum(extract(epoch from greatest(
      interval '0 seconds',
      least(r.locked_until, v_as_of) - r.reviewed_at
    ))) > 0
  ), ranked as (
    select row_number() over (order by total_hold_seconds desc, display_name, player_id)::int as rank,
           player_id, display_name, total_hold_seconds
    from totals
    order by total_hold_seconds desc, display_name, player_id
    limit 10
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'rank', rank,
    'player_id', player_id,
    'display_name', display_name,
    'total_hold_seconds', total_hold_seconds
  ) order by rank), '[]'::jsonb)
  into v_entries
  from ranked;

  return jsonb_build_object('ok', true, 'as_of', v_as_of, 'entries', v_entries);
end $$;

revoke all on function public.get_hold_time_leaderboard() from public, anon;
grant execute on function public.get_hold_time_leaderboard() to authenticated;
