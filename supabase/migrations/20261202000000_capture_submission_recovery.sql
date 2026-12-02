-- Capture Submission and Recovery: fresh GPS replaces the initial-photo deadline.
-- Reuse the established in_progress_ttl as the maximum GPS fix age (default 10m),
-- not a limit on how long a player may keep an unfinished photo draft.
-- No changes to hold duration, moderator decisions, or Storage read/write ownership.

create or replace function private.can_upload_capture_photo(object_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.captures c
    where c.player_id = (select auth.uid())
      and object_name = c.player_id::text || '/' || c.id::text || '.jpg'
      and c.status = 'in_progress'
  )
$$;

-- Existing clients must reload; the former one-argument route must not bypass GPS.
create or replace function public.submit_capture(p_capture_id uuid) returns jsonb
language sql volatile security definer set search_path = '' as $$
  select jsonb_build_object('ok', false, 'code', 'gps_required')
$$;

create function public.submit_capture(
  p_capture_id uuid, p_latitude double precision, p_longitude double precision,
  p_accuracy_m double precision, p_position_at timestamptz
) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_capture public.captures;
  v_monument public.monuments;
  v_settings public.game_settings;
  v_role public.app_role;
  v_distance double precision;
  v_point extensions.geography;
  v_path text;
begin
  if v_uid is null then raise exception 'Not signed in' using errcode = '42501'; end if;
  -- Same monument-first order as decide_capture: serialize submission with approvals.
  select mo.* into v_monument from public.monuments mo
  join public.captures c on c.monument_id = mo.id
  where c.id = p_capture_id and c.player_id = v_uid for update of mo;
  if not found then return jsonb_build_object('ok', false, 'code', 'not_found'); end if;
  select role into v_role from public.profiles where id = v_uid for update;
  if v_role is distinct from 'player' then return jsonb_build_object('ok', false, 'code', 'not_a_player'); end if;
  select * into v_capture from public.captures where id = p_capture_id and player_id = v_uid for update;
  if not found then return jsonb_build_object('ok', false, 'code', 'not_found'); end if;
  -- A lost successful response is safe to retry, including after approval.
  if v_capture.status in ('pending', 'approved') then
    return jsonb_build_object('ok', true, 'capture_id', v_capture.id, 'status', v_capture.status);
  end if;
  if v_capture.status <> 'in_progress' then return jsonb_build_object('ok', false, 'code', 'not_in_progress'); end if;
  if not v_monument.active then return jsonb_build_object('ok', false, 'code', 'monument_unavailable'); end if;
  select * into v_settings from public.game_settings;
  if p_latitude is null or p_longitude is null or p_accuracy_m is null
    or p_latitude not between -90 and 90 or p_longitude not between -180 and 180
    or p_accuracy_m <= 0 or p_accuracy_m in ('NaN'::float8, 'Infinity'::float8) then
    return jsonb_build_object('ok', false, 'code', 'bad_position');
  end if;
  if p_position_at is null or not isfinite(p_position_at)
    or p_position_at > clock_timestamp()
    or p_position_at < clock_timestamp() - v_settings.in_progress_ttl then
    return jsonb_build_object('ok', false, 'code', 'stale_position');
  end if;
  if p_accuracy_m > v_settings.max_accuracy_m then
    return jsonb_build_object('ok', false, 'code', 'inaccurate', 'max_accuracy_m', v_settings.max_accuracy_m);
  end if;
  v_point := extensions.st_setsrid(extensions.st_makepoint(p_longitude, p_latitude), 4326)::extensions.geography;
  v_distance := extensions.st_distance(v_point, v_monument.location);
  if v_distance > v_monument.capture_radius_m then
    return jsonb_build_object('ok', false, 'code', 'too_far', 'distance_m', ceil(v_distance), 'radius_m', v_monument.capture_radius_m);
  end if;
  if exists (select 1 from public.capture_reviews r where r.monument_id = v_monument.id
             and r.decision = 'approved' and r.locked_until > clock_timestamp()) then
    return jsonb_build_object('ok', false, 'code', 'held');
  end if;
  if exists (select 1 from public.captures c where c.player_id = v_uid
             and c.monument_id = v_monument.id and c.status = 'pending') then
    return jsonb_build_object('ok', false, 'code', 'already_pending');
  end if;
  v_path := v_uid::text || '/' || v_capture.id::text || '.jpg';
  if not exists (select 1 from storage.objects where bucket_id = 'capture-photos' and name = v_path) then
    return jsonb_build_object('ok', false, 'code', 'photo_missing');
  end if;
  update public.captures set status = 'pending', photo_path = v_path, submitted_at = clock_timestamp(),
    reported_latitude = p_latitude, reported_longitude = p_longitude,
    reported_accuracy_m = p_accuracy_m, distance_m = v_distance
  where id = v_capture.id;
  return jsonb_build_object('ok', true, 'capture_id', v_capture.id, 'status', 'pending');
end $$;
revoke all on function public.submit_capture(uuid, double precision, double precision, double precision, timestamptz) from public, anon;
grant execute on function public.submit_capture(uuid, double precision, double precision, double precision, timestamptz) to authenticated;

-- Keep the existing start checks and flags; only make same-monument retries idempotent.
create or replace function public.start_capture(
  p_monument_id uuid,
  p_latitude double precision,
  p_longitude double precision,
  p_accuracy_m double precision
) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_role public.app_role;
  v_settings public.game_settings;
  v_monument public.monuments;
  v_point extensions.geography;
  v_distance double precision;
  v_holder_id uuid;
  v_holder_name text;
  v_locked_until timestamptz;
  v_prev public.captures;
  v_jump double precision;
  v_hours double precision;
  v_flags text[] := '{}';
  v_capture public.captures;
begin
  if v_uid is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  -- Monument first, consistent with submission and moderator approval.
  select * into v_monument from public.monuments where id = p_monument_id for update;
  if not found or not v_monument.active then
    return jsonb_build_object('ok', false, 'code', 'monument_unavailable');
  end if;

  -- Lock the caller's profile: one capture start at a time per player, so a
  -- double tap cannot race the "replace the in-progress capture" step.
  select role into v_role from public.profiles where id = v_uid for update;
  if v_role is null then
    raise exception 'No profile for this account' using errcode = '42501';
  end if;
  if v_role <> 'player' then
    return jsonb_build_object('ok', false, 'code', 'not_a_player');
  end if;



  if p_latitude is null or p_longitude is null or p_accuracy_m is null
     or p_latitude not between -90 and 90 or p_longitude not between -180 and 180
     or p_accuracy_m <= 0 or p_accuracy_m in ('NaN'::float8, 'Infinity'::float8) then
    return jsonb_build_object('ok', false, 'code', 'bad_position');
  end if;

  select * into v_settings from public.game_settings;

  if p_accuracy_m > v_settings.max_accuracy_m then
    return jsonb_build_object('ok', false, 'code', 'inaccurate',
      'accuracy_m', round(p_accuracy_m::numeric), 'max_accuracy_m', v_settings.max_accuracy_m);
  end if;

  v_point := extensions.st_setsrid(extensions.st_makepoint(p_longitude, p_latitude), 4326)::extensions.geography;
  v_distance := extensions.st_distance(v_point, v_monument.location);
  if v_distance > v_monument.capture_radius_m then
    return jsonb_build_object('ok', false, 'code', 'too_far',
      'distance_m', ceil(v_distance), 'radius_m', v_monument.capture_radius_m);
  end if;

  select c.player_id, p.display_name, r.locked_until
    into v_holder_id, v_holder_name, v_locked_until
  from public.capture_reviews r
  join public.captures c on c.id = r.capture_id
  join public.profiles p on p.id = c.player_id
  where r.monument_id = v_monument.id and r.decision = 'approved' and r.locked_until > now()
  order by r.locked_until desc
  limit 1;
  if found then
    return jsonb_build_object('ok', false,
      'code', case when v_holder_id = v_uid then 'held_by_you' else 'held' end,
      'holder_name', v_holder_name, 'locked_until', v_locked_until,
      'distance_m', round(v_distance));
  end if;

  if exists (select 1 from public.captures
             where player_id = v_uid and monument_id = v_monument.id and status = 'pending') then
    return jsonb_build_object('ok', false, 'code', 'already_pending');
  end if;

  -- Moderator flags, against the player's previous capture start.
  select * into v_prev from public.captures
  where player_id = v_uid
  order by started_at desc
  limit 1;
  if found then
    v_jump := extensions.st_distance(v_prev.reported_position, v_point);
    v_hours := greatest(extract(epoch from (now() - v_prev.started_at)), 1) / 3600.0;
    if v_jump >= v_settings.impossible_travel_min_m
       and (v_jump / 1000.0) / v_hours > v_settings.impossible_travel_kmh then
      v_flags := array_append(v_flags, 'impossible_travel');
    end if;
    if v_prev.reported_latitude = p_latitude and v_prev.reported_longitude = p_longitude then
      v_flags := array_append(v_flags, 'repeated_position');
    end if;
  end if;
  if v_distance <= v_settings.exact_pin_m then
    v_flags := array_append(v_flags, 'exact_pin');
  end if;

  -- Repeated starts of the same monument return the existing server draft.
  select * into v_capture from public.captures
  where player_id = v_uid and monument_id = v_monument.id and status = 'in_progress';
  if found then
    return jsonb_build_object('ok', true, 'capture', jsonb_build_object('id', v_capture.id));
  end if;

  delete from public.captures where player_id = v_uid and status = 'in_progress';

  insert into public.captures (monument_id, player_id, reported_latitude, reported_longitude,
                               reported_accuracy_m, distance_m, flags)
  values (v_monument.id, v_uid, p_latitude, p_longitude, p_accuracy_m, v_distance, v_flags)
  returning * into v_capture;

  return jsonb_build_object('ok', true, 'capture', jsonb_build_object(
    'id', v_capture.id,
    'monument_id', v_capture.monument_id,
    'distance_m', round(v_capture.distance_m::numeric, 1),
    'accuracy_m', v_capture.reported_accuracy_m,
    'flags', to_jsonb(v_capture.flags),
    'started_at', v_capture.started_at,
    'expires_at', v_capture.started_at + v_settings.in_progress_ttl
  ));
end $$;
