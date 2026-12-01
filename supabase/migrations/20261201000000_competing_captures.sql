-- Sprint 5 / migration 13: competing captures and system rejections.
--
-- Until now, two players could both have a capture of the same monument
-- waiting for review. Approving one left the other in the queue, and a
-- moderator who opened it got "already held, reject it instead". Now:
--
--   1. Approving a capture rejects every OTHER pending capture of that
--      monument in the same transaction, as a SYSTEM decision. The player
--      sees the reason; the moderator's queue no longer shows them.
--   2. A capture of a monument that has been deactivated cannot be approved
--      (code "monument_inactive"). It can still be rejected.
--
-- A system decision is a review with no moderator: moderator_id is null and
-- decided_by_system is true. The two always go together, and the system only
-- ever rejects. The app tells the two kinds apart by decided_by_system (or,
-- equivalently, by moderator_id being null).
--
-- Locking is unchanged in shape: the monument row first, then the capture
-- being decided, then (on approval) the competing captures. Every caller
-- takes the monument lock first, so a second moderator approving a competing
-- capture waits, then re-reads it, finds it already rejected, and gets
-- "already_decided". The one_holder_at_a_time constraint stays underneath.
--
-- Not covered here: a competing capture that is still in_progress (photo not
-- yet submitted) when the approval lands. It becomes pending afterwards and
-- approving it returns "already_held" as before; re-checking the hold at
-- submit time belongs to submit_capture().

alter table public.capture_reviews
  alter column moderator_id drop not null,
  add column decided_by_system boolean not null default false,
  add constraint system_or_moderator check (decided_by_system = (moderator_id is null)),
  add constraint system_only_rejects check (not decided_by_system or decision = 'rejected');

create or replace function public.decide_capture(p_capture_id uuid, p_decision text, p_reason text default '')
returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_role public.app_role;
  v_monument_id uuid;
  v_monument_active boolean;
  v_capture public.captures;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_lock interval;
  v_holder_name text;
  v_locked_until timestamptz;
  v_review public.capture_reviews;
  v_auto_rejected int := 0;
begin
  if v_uid is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  select role into v_role from public.profiles where id = v_uid;
  if v_role is distinct from 'moderator' then
    return jsonb_build_object('ok', false, 'code', 'not_a_moderator');
  end if;
  if p_decision is null or p_decision not in ('approved', 'rejected') then
    return jsonb_build_object('ok', false, 'code', 'bad_decision');
  end if;

  select monument_id into v_monument_id from public.captures where id = p_capture_id;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'not_found');
  end if;

  -- 1. Monument first: serialises every decision on this monument.
  select active into v_monument_active from public.monuments where id = v_monument_id for update;

  -- 2. Then the capture, re-read under the lock.
  select * into v_capture from public.captures where id = p_capture_id for update;
  if v_capture.status <> 'pending' then
    return jsonb_build_object('ok', false, 'code', 'already_decided', 'status', v_capture.status);
  end if;
  if v_capture.player_id = v_uid then
    return jsonb_build_object('ok', false, 'code', 'own_capture');
  end if;

  if p_decision = 'rejected' then
    if char_length(v_reason) < 3 then
      return jsonb_build_object('ok', false, 'code', 'reason_required');
    end if;
    insert into public.capture_reviews (capture_id, monument_id, moderator_id, decision, reason)
    values (v_capture.id, v_capture.monument_id, v_uid, 'rejected', v_reason)
    returning * into v_review;
    update public.captures set status = 'rejected' where id = v_capture.id;
    return jsonb_build_object('ok', true, 'decision', 'rejected', 'review_id', v_review.id);
  end if;

  -- 3. Approve: the monument must still be active...
  if not v_monument_active then
    return jsonb_build_object('ok', false, 'code', 'monument_inactive');
  end if;

  -- ...and nobody may hold it right now (by the database clock).
  select p.display_name, r.locked_until into v_holder_name, v_locked_until
  from public.capture_reviews r
  join public.captures c on c.id = r.capture_id
  join public.profiles p on p.id = c.player_id
  where r.monument_id = v_capture.monument_id and r.decision = 'approved' and r.locked_until > now()
  order by r.locked_until desc
  limit 1;
  if found then
    return jsonb_build_object('ok', false, 'code', 'already_held',
      'holder_name', v_holder_name, 'locked_until', v_locked_until);
  end if;

  select lock_duration into v_lock from public.game_settings;
  begin
    insert into public.capture_reviews (capture_id, monument_id, moderator_id, decision, reason, locked_until)
    values (v_capture.id, v_capture.monument_id, v_uid, 'approved', v_reason, now() + v_lock)
    returning * into v_review;
  exception when exclusion_violation then
    -- The constraint is the last line of defence; report it like the re-check.
    return jsonb_build_object('ok', false, 'code', 'already_held');
  end;
  update public.captures set status = 'approved' where id = v_capture.id;

  -- 4. Reject every other capture of this monument still waiting for review.
  with competing as (
    select c.id, c.monument_id
    from public.captures c
    where c.monument_id = v_capture.monument_id
      and c.status = 'pending'
      and c.id <> v_capture.id
    order by c.id
    for update
  ), reviewed as (
    insert into public.capture_reviews (capture_id, monument_id, moderator_id, decided_by_system, decision, reason)
    select id, monument_id, null, true, 'rejected',
           'Another player''s capture of this monument was approved first.'
    from competing
    returning capture_id
  )
  update public.captures c set status = 'rejected'
  from reviewed
  where c.id = reviewed.capture_id;
  get diagnostics v_auto_rejected = row_count;

  return jsonb_build_object('ok', true, 'decision', 'approved', 'review_id', v_review.id,
    'locked_until', v_review.locked_until, 'auto_rejected', v_auto_rejected);
end $$;

revoke all on function public.decide_capture(uuid, text, text) from public, anon;
grant execute on function public.decide_capture(uuid, text, text) to authenticated;
