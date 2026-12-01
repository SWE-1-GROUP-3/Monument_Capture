-- Sprint 5 / migration 14: how many captures are waiting on each monument.
--
-- get_map() now also returns, for every monument, "pending_count": the number
-- of captures of it waiting for a moderator. Players use it to decide whether
-- to risk a capture: approving one rejects the others (migration 13).
--
-- Only the count is exposed, never who submitted or when. Everything else in
-- get_map() is unchanged; the review queue already lists pending captures
-- oldest first (review_queue() orders by submitted_at).

create index captures_monument_pending_idx
  on public.captures (monument_id) where status = 'pending';

create or replace function public.get_map() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'server_now', now(),
    'monuments', coalesce(
      jsonb_agg(
        jsonb_build_object(
          'id', mo.id,
          'slug', mo.slug,
          'name', mo.name,
          'neighborhood', mo.neighborhood,
          'description', mo.description,
          'icon', mo.icon,
          'latitude', mo.latitude,
          'longitude', mo.longitude,
          'capture_radius_m', mo.capture_radius_m,
          'active', mo.active,
          'is_test', mo.is_test,
          'pending_count', pc.n,
          'hold', case when h.capture_id is null then null else jsonb_build_object(
            'capture_id', h.capture_id,
            'holder_id', h.player_id,
            'holder_name', h.display_name,
            'held_since', h.reviewed_at,
            'locked_until', h.locked_until
          ) end
        )
        order by mo.is_test, mo.name
      ) filter (where mo.id is not null),
      '[]'::jsonb
    )
  )
  from public.monuments mo
  left join lateral (
    -- At most one row can match: the one_holder_at_a_time constraint forbids
    -- overlapping approved locks on a monument.
    select r.capture_id, c.player_id, p.display_name, r.reviewed_at, r.locked_until
    from public.capture_reviews r
    join public.captures c on c.id = r.capture_id
    join public.profiles p on p.id = c.player_id
    where r.monument_id = mo.id
      and r.decision = 'approved'
      and r.locked_until > now()
    order by r.locked_until desc
    limit 1
  ) h on true
  cross join lateral (
    select count(*)::int as n
    from public.captures c
    where c.monument_id = mo.id and c.status = 'pending'
  ) pc
  where (select auth.uid()) is not null
    and (mo.active or (select private.is_moderator()))
$$;

revoke all on function public.get_map() from public, anon;
grant execute on function public.get_map() to authenticated;
