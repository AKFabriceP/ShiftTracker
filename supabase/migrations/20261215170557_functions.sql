-- Business rules: triggers and RPC functions (T1.4 to T1.7).

-- ===========================================================================
-- T1.4 - shifts_rules: every rule of a shift, before insert and update
-- ===========================================================================
-- app.context (set_config(..., true), transaction only) is set by system functions:
--   clock      clock_in / clock_out    no range check; source stays 'clock'
--   close      nightly_close           no employee rules, no range check; auto_closed kept
--   regularize regularize_shifts       no range check
--   purge      purge_retention         delete allowed in a locked period (shifts_delete)
-- A client cannot set it: set_config lives in pg_catalog, not exposed by the API.

create function trg_shifts_rules() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  p       settings%rowtype;
  v_admin boolean := is_admin();
  v_user  uuid    := auth.uid();
  v_ctx   text    := coalesce(current_setting('app.context', true), '');
  v_day   date;
begin
  select * into p from settings where id = 1;

  -- 1. Non-admin rules. Skipped for system work: nightly close and regularization,
  --    and writes with no signed-in user (seed, SQL console, secret key).
  if not v_admin and v_user is not null and v_ctx not in ('close', 'regularize') then
    new.employee_id := v_user;
    if tg_op = 'INSERT' then
      new.status := 'submitted';
      if v_ctx <> 'clock' and new.source <> 'manual' then
        new.source := 'manual';                          -- 'clock' only through clock_in
      end if;
    else
      if new.status = 'approved' and old.status <> 'approved' then
        raise exception 'APPROVAL_FORBIDDEN' using errcode = 'P0001';
      end if;
      if old.status = 'approved'
         and (new.starts_at, new.ends_at, new.position_id)
             is distinct from (old.starts_at, old.ends_at, old.position_id) then
        new.status := 'submitted';                       -- "Needs re-approval" badge
      end if;
      if old.source = 'clock' and v_ctx <> 'clock'
         and (new.starts_at is distinct from old.starts_at
              or new.ends_at is distinct from old.ends_at) then
        new.source := 'manual';
      end if;
    end if;
  end if;

  -- 2. Active position (insert or position change) - D3
  if (tg_op = 'INSERT' or new.position_id is distinct from old.position_id)
     and not exists (select 1 from positions where id = new.position_id and active) then
    raise exception 'POSITION_INACTIVE' using errcode = 'P0001';
  end if;

  -- 3. Same local day (no crossing midnight)
  v_day := (new.starts_at at time zone p.timezone)::date;
  if new.ends_at is not null and (new.ends_at at time zone p.timezone)::date <> v_day then
    raise exception 'SHIFT_CROSSES_MIDNIGHT' using errcode = 'P0001';
  end if;

  -- 4. Allowed time range: only bounds entered or changed by hand - D2
  if v_ctx not in ('clock', 'close', 'regularize') then
    if ((tg_op = 'INSERT' or new.starts_at is distinct from old.starts_at)
          and (new.starts_at at time zone p.timezone)::time < p.min_time)
       or (new.ends_at is not null
          and (tg_op = 'INSERT' or new.ends_at is distinct from old.ends_at)
          and (new.ends_at at time zone p.timezone)::time > p.max_time) then
      raise exception 'SHIFT_OUT_OF_RANGE' using errcode = 'P0001';
    end if;
  end if;
  if tg_op = 'UPDATE' and v_ctx <> 'close' and new.ends_at is distinct from old.ends_at then
    new.auto_closed := false;                            -- end corrected: the warning goes away
  end if;

  -- 5. Locked period: new date, and old date on update (admin included)
  if exists (select 1 from periods
             where locked and v_day between start_date and end_date)
     or (tg_op = 'UPDATE' and exists (
             select 1 from periods
             where locked
               and (old.starts_at at time zone p.timezone)::date between start_date and end_date)) then
    raise exception 'PERIOD_LOCKED' using errcode = 'P0001';
  end if;

  -- 6. Link to the day's assignment (closest planned start, not yet clocked) - D5, D7
  if tg_op = 'INSERT' and new.assignment_id is null then
    select a.id into new.assignment_id
      from assignments a
     where a.employee_id = new.employee_id and a.work_date = v_day
       and not exists (select 1 from shifts q2 where q2.assignment_id = a.id)
     order by abs(extract(epoch from a.planned_start - (new.starts_at at time zone p.timezone)::time))
     limit 1;
  end if;
  if tg_op = 'INSERT' and new.assignment_id is not null then
    update assignments set status = 'clocked'
     where id = new.assignment_id and status <> 'clocked';
  end if;

  if tg_op = 'UPDATE' then
    new.updated_by := v_user;
    new.updated_at := now();
  end if;
  return new;
end $$;

create trigger shifts_rules before insert or update on shifts
for each row execute function trg_shifts_rules();

-- ===========================================================================
-- T1.5 - shifts_delete: no delete in a locked period, except the purge (D1)
-- ===========================================================================
create function trg_shifts_delete() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_purge boolean := coalesce(current_setting('app.context', true), '') = 'purge';
begin
  -- the retention purge is the only thing allowed to delete from a locked period
  if not v_purge
     and exists (select 1 from periods pe, settings pa
                 where pe.locked
                   and (old.starts_at at time zone pa.timezone)::date
                       between pe.start_date and pe.end_date) then
    raise exception 'PERIOD_LOCKED' using errcode = 'P0001';
  end if;
  -- the linked assignment goes back to 'scheduled' (the next nightly close
  -- marks it 'absent' if its day is past)
  if old.assignment_id is not null and not v_purge then
    update assignments set status = 'scheduled' where id = old.assignment_id;
  end if;
  return old;
end $$;

create trigger shifts_delete before delete on shifts
for each row execute function trg_shifts_delete();

-- ===========================================================================
-- T1.5 - audit: before/after of every change, with its author
-- ===========================================================================
-- security definer: audit_log has no insert policy, so nobody can forge or
-- erase it through the API. auth.uid() is still the caller here, so
-- created_by (default auth.uid()) is the real author.
create function trg_audit() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- the retention purge (D1) must not copy the purged data back into the
  -- audit, where it would be kept 3 more years
  if coalesce(current_setting('app.context', true), '') = 'purge' then
    return null;
  end if;
  insert into audit_log (table_name, row_id, action, old_data, new_data)
  values (tg_table_name,
          coalesce(to_jsonb(new) ->> 'id', to_jsonb(old) ->> 'id',
                   (to_jsonb(new) ->> 'shift_a') || '-' || (to_jsonb(new) ->> 'shift_b'),
                   (to_jsonb(old) ->> 'shift_a') || '-' || (to_jsonb(old) ->> 'shift_b')),
          tg_op,
          case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
          case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end);
  return null;
end $$;

-- one "after" trigger per audited table
create trigger audit after insert or update or delete on shifts
  for each row execute function trg_audit();
create trigger audit after insert or update or delete on profiles
  for each row execute function trg_audit();
create trigger audit after insert or update or delete on positions
  for each row execute function trg_audit();
create trigger audit after insert or update or delete on periods
  for each row execute function trg_audit();
create trigger audit after insert or update or delete on settings
  for each row execute function trg_audit();
create trigger audit after insert or update or delete on accepted_conflicts
  for each row execute function trg_audit();
create trigger audit after insert or update or delete on shift_templates
  for each row execute function trg_audit();
create trigger audit after insert or update or delete on assignments
  for each row execute function trg_audit();

-- ===========================================================================
-- T1.6 - RPC: clocking and management
-- Common pattern: security definer, explicit role check for admin functions,
-- targeted grant execute. Live clocking uses the server's now(): the phone
-- clock is never trusted.
-- ===========================================================================

-- --- clocking (any active signed-in user) ----------------------------------
create function clock_in(p_position bigint default null) returns shifts
language plpgsql security definer set search_path = public as $$
declare
  v            shifts;
  pa           settings;
  v_assignment assignments;
  v_position   bigint;
begin
  if not exists (select 1 from profiles where id = auth.uid() and active) then
    raise exception 'ACCESS_DENIED' using errcode = 'P0001';
  end if;
  perform set_config('app.context', 'clock', true);     -- clocking allowed at any time (D2)
  select * into pa from settings where id = 1;
  -- closest assignment of the day, for the default position and the link
  select a.* into v_assignment from assignments a
   where a.employee_id = auth.uid() and a.work_date = (now() at time zone pa.timezone)::date
     and not exists (select 1 from shifts q where q.assignment_id = a.id)
   order by abs(extract(epoch from a.planned_start - (now() at time zone pa.timezone)::time))
   limit 1;
  v_position := coalesce(p_position, v_assignment.position_id,
                         (select default_position_id from profiles where id = auth.uid()));
  if v_position is null then
    raise exception 'POSITION_REQUIRED' using errcode = 'P0001';
  end if;
  insert into shifts (employee_id, position_id, starts_at, source, assignment_id)
  values (auth.uid(), v_position, now(), 'clock', v_assignment.id)
  returning * into v;                                   -- 23505 -> SHIFT_ALREADY_OPEN
  return v;
end $$;

create function clock_out() returns shifts
language plpgsql security definer set search_path = public as $$
declare v shifts;
begin
  perform set_config('app.context', 'clock', true);
  update shifts set ends_at = now()
   where employee_id = auth.uid() and ends_at is null
  returning * into v;
  if v.id is null then
    -- also after the nightly close: the front then shows "closed automatically at ..."
    raise exception 'NO_OPEN_SHIFT' using errcode = 'P0001';
  end if;
  return v;
end $$;

-- --- own profile ------------------------------------------------------------
-- the only write an employee may do on their profile
create function set_language(p_language text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update profiles set language = p_language where id = auth.uid();  -- check: fr / en
end $$;

-- --- admin: approval, conflicts, periods -------------------------------------
create function approve_shifts(p_ids bigint[]) returns int
language plpgsql security definer set search_path = public as $$
declare v_count int;
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  update shifts set status = 'approved'
   where id = any(p_ids) and status <> 'approved';      -- locked period -> PERIOD_LOCKED
  get diagnostics v_count = row_count;
  return v_count;
end $$;

create function accept_conflict(p_a bigint, p_b bigint, p_note text) returns accepted_conflicts
language plpgsql security definer set search_path = public as $$
declare v accepted_conflicts;
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  if coalesce(trim(p_note), '') = '' then
    raise exception 'CONFLICT_NOTE_REQUIRED' using errcode = 'P0001';
  end if;
  insert into accepted_conflicts (shift_a, shift_b, note)
  values (least(p_a, p_b), greatest(p_a, p_b), trim(p_note))   -- check (shift_a < shift_b)
  returning * into v;
  return v;
end $$;

create function lock_period(p_id bigint, p_approve_remaining boolean default false)
returns periods
language plpgsql security definer set search_path = public as $$
declare pe periods; pa settings;
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  select * into pe from periods where id = p_id for update;
  if pe.id is null then raise exception 'PERIOD_NOT_FOUND' using errcode = 'P0001'; end if;
  select * into pa from settings where id = 1;

  -- shifts of the period (local date of the start)
  if exists (select 1 from shifts q
             where (q.starts_at at time zone pa.timezone)::date between pe.start_date and pe.end_date
               and q.ends_at is null) then
    raise exception 'PERIOD_HAS_OPEN_SHIFTS' using errcode = 'P0001';
  end if;
  if exists (select 1 from v_conflicts c join shifts q on q.id = c.shift_a
             where (q.starts_at at time zone pa.timezone)::date between pe.start_date and pe.end_date) then
    raise exception 'PERIOD_HAS_CONFLICTS' using errcode = 'P0001';
  end if;
  if exists (select 1 from shifts q
             where (q.starts_at at time zone pa.timezone)::date between pe.start_date and pe.end_date
               and q.status = 'submitted') then
    if not p_approve_remaining then
      raise exception 'PERIOD_HAS_UNAPPROVED' using errcode = 'P0001';
    end if;
    update shifts q set status = 'approved'
     where (q.starts_at at time zone pa.timezone)::date between pe.start_date and pe.end_date
       and q.status = 'submitted';
  end if;

  update periods set locked = true, locked_at = now(),
                     locked_by = auth.uid(), frozen_rounding = pa.rounding_minutes
   where id = p_id returning * into pe;
  return pe;
end $$;

create function unlock_period(p_id bigint) returns periods
language plpgsql security definer set search_path = public as $$
declare pe periods;
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  -- frozen_rounding back to null, otherwise a stale rounding would stay frozen
  update periods set locked = false, locked_at = null, locked_by = null, frozen_rounding = null
   where id = p_id returning * into pe;
  if pe.id is null then raise exception 'PERIOD_NOT_FOUND' using errcode = 'P0001'; end if;
  return pe;                                            -- the audit trigger logs it
end $$;

-- --- admin: profiles (called by the admin-employees Edge Function with the
-- admin's JWT, so auth.uid() - and audit_log.created_by - is the admin, D4) ---
create function normalize_email(p text) returns text
language sql immutable as $$ select nullif(lower(trim(p)), '') $$;

create function normalize_phone(p text) returns text
language sql immutable as $$ select nullif(regexp_replace(coalesce(p, ''), '\D', '', 'g'), '') $$;

-- refuses to leave the application without an active admin
create function check_last_admin(p_id uuid, p_role user_role, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if (p_role <> 'admin' or not p_active)
     and exists (select 1 from profiles where id = p_id and role = 'admin' and active)
     and not exists (select 1 from profiles where id <> p_id and role = 'admin' and active) then
    raise exception 'LAST_ADMIN' using errcode = 'P0001';
  end if;
end $$;

create function admin_create_profile(p_id uuid, p_fields jsonb) returns profiles
language plpgsql security definer set search_path = public as $$
declare v profiles;
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  insert into profiles (id, employee_number, first_name, last_name, email, phone,
                        role, default_position_id, language, active)
  values (p_id,
          trim(p_fields ->> 'employee_number'),
          trim(p_fields ->> 'first_name'),
          trim(p_fields ->> 'last_name'),
          normalize_email(p_fields ->> 'email'),
          normalize_phone(p_fields ->> 'phone'),
          coalesce((p_fields ->> 'role')::user_role, 'employee'),
          (p_fields ->> 'default_position_id')::bigint,
          coalesce(p_fields ->> 'language', (select default_language from settings where id = 1)),
          coalesce((p_fields ->> 'active')::boolean, true))
  returning * into v;
  return v;
exception when unique_violation then
  raise exception 'IDENTIFIER_IN_USE' using errcode = 'P0001';
end $$;

-- only the keys present in p_fields change; "unlock": true resets the PIN lock
create function admin_update_profile(p_id uuid, p_fields jsonb) returns profiles
language plpgsql security definer set search_path = public as $$
declare v profiles;
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  select * into v from profiles where id = p_id for update;
  if v.id is null then raise exception 'NOT_FOUND' using errcode = 'P0001'; end if;

  if p_fields ? 'employee_number' then v.employee_number := trim(p_fields ->> 'employee_number'); end if;
  if p_fields ? 'first_name'      then v.first_name := trim(p_fields ->> 'first_name'); end if;
  if p_fields ? 'last_name'       then v.last_name  := trim(p_fields ->> 'last_name'); end if;
  if p_fields ? 'email'           then v.email := normalize_email(p_fields ->> 'email'); end if;
  if p_fields ? 'phone'           then v.phone := normalize_phone(p_fields ->> 'phone'); end if;
  if p_fields ? 'role'            then v.role := (p_fields ->> 'role')::user_role; end if;
  if p_fields ? 'default_position_id' then
    v.default_position_id := (p_fields ->> 'default_position_id')::bigint;
  end if;
  if p_fields ? 'language'        then v.language := p_fields ->> 'language'; end if;
  if p_fields ? 'active'          then v.active := (p_fields ->> 'active')::boolean; end if;
  if coalesce((p_fields ->> 'unlock')::boolean, false) then
    v.pin_failures := 0;
    v.locked_until := null;
  end if;

  perform check_last_admin(p_id, v.role, v.active);

  update profiles set
    employee_number = v.employee_number, first_name = v.first_name, last_name = v.last_name,
    email = v.email, phone = v.phone, role = v.role,
    default_position_id = v.default_position_id, language = v.language, active = v.active,
    pin_failures = v.pin_failures, locked_until = v.locked_until
   where id = p_id
  returning * into v;
  return v;
exception when unique_violation then
  raise exception 'IDENTIFIER_IN_USE' using errcode = 'P0001';
end $$;

-- --- keep-alive, callable without sign-in -----------------------------------
create function ping() returns text language sql stable as $$ select 'pong' $$;

-- --- execute rights ---------------------------------------------------------
-- (closed by default since the rls migration: helpers and trigger functions stay closed)
grant execute on function ping() to anon, authenticated;
grant execute on function clock_in(bigint)                      to authenticated;
grant execute on function clock_out()                           to authenticated;
grant execute on function set_language(text)                    to authenticated;
grant execute on function approve_shifts(bigint[])              to authenticated;
grant execute on function accept_conflict(bigint, bigint, text) to authenticated;
grant execute on function lock_period(bigint, boolean)          to authenticated;
grant execute on function unlock_period(bigint)                 to authenticated;
grant execute on function admin_create_profile(uuid, jsonb)     to authenticated;
grant execute on function admin_update_profile(uuid, jsonb)     to authenticated;

-- ===========================================================================
-- T1.7 - Rounding, totals, details, regularization
-- Rounding is applied only when computing: raw data never changes. A locked
-- period uses its frozen_rounding, an open one the current setting.
-- ===========================================================================
create function round_time(ts timestamptz, minutes int) returns timestamptz
language sql immutable as $$
  select case when minutes = 0 or ts is null then ts
         else to_timestamp(round(extract(epoch from ts) / (minutes * 60))
                           * minutes * 60) end
$$;

-- hours per employee for a period (admin only; security invoker: RLS applies too)
create function fn_totals(p_period bigint)
returns table (employee_id uuid, employee_number text, first_name text, last_name text,
               hours numeric, shift_count int, unapproved_count int, open_count int)
language plpgsql stable security invoker set search_path = public as $$
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  return query
  with pe as (
    select pe.start_date, pe.end_date, pa.timezone,
           coalesce(pe.frozen_rounding, pa.rounding_minutes)::int as rounding
    from periods pe cross join settings pa where pe.id = p_period
  ), q as (
    select q.* from shifts q, pe
    where (q.starts_at at time zone pe.timezone)::date between pe.start_date and pe.end_date
  )
  select p.id, p.employee_number, p.first_name, p.last_name,
         round(coalesce(sum(extract(epoch from round_time(q.ends_at, pe.rounding)
                                             - round_time(q.starts_at, pe.rounding)))
                        filter (where q.ends_at is not null), 0) / 3600.0, 2),
         count(q.id)::int,
         (count(q.id) filter (where q.status = 'submitted'))::int,
         (count(q.id) filter (where q.ends_at is null))::int
  from profiles p
  cross join pe
  left join q on q.employee_id = p.id
  group by p.id, p.employee_number, p.first_name, p.last_name
  having count(q.id) > 0 or bool_or(p.active)
  order by p.last_name, p.first_name;
end $$;

-- one line per shift, for the CSV export (admin only)
create function fn_details(p_period bigint)
returns table (shift_id bigint, employee_number text, first_name text, last_name text,
               local_date date, position_name text, local_start time, local_end time,
               planned_start time, planned_end time, raw_hours numeric, rounded_hours numeric,
               status shift_status, source shift_source, auto_closed boolean,
               unscheduled boolean, note text)
language plpgsql stable security invoker set search_path = public as $$
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  return query
  with pe as (
    select pe.start_date, pe.end_date, pa.timezone,
           coalesce(pe.frozen_rounding, pa.rounding_minutes)::int as rounding
    from periods pe cross join settings pa where pe.id = p_period
  )
  select q.id, p.employee_number, p.first_name, p.last_name,
         (q.starts_at at time zone pe.timezone)::date,
         po.name,
         (q.starts_at at time zone pe.timezone)::time,
         (q.ends_at at time zone pe.timezone)::time,
         a.planned_start, a.planned_end,
         round(extract(epoch from q.ends_at - q.starts_at) / 3600.0, 2),
         round(extract(epoch from round_time(q.ends_at, pe.rounding)
                                - round_time(q.starts_at, pe.rounding)) / 3600.0, 2),
         q.status, q.source, q.auto_closed, (q.assignment_id is null), q.note
  from shifts q
  cross join pe
  join profiles p   on p.id = q.employee_id
  join positions po on po.id = q.position_id
  left join assignments a on a.id = q.assignment_id
  where (q.starts_at at time zone pe.timezone)::date between pe.start_date and pe.end_date
  order by p.last_name, p.first_name, q.starts_at;
end $$;

-- D2: brings closed shifts back inside the allowed range by changing the
-- stored hours (the audit keeps the originals). Exactly one target: a period
-- or a selection. A shift entirely out of range is left as is and returned.
create function regularize_shifts(p_period bigint default null, p_ids bigint[] default null)
returns table (updated_count int, out_of_range_ids bigint[])
language plpgsql security definer set search_path = public as $$
declare pa settings; pe periods;
begin
  if not is_admin() then raise exception 'ACCESS_DENIED' using errcode = 'P0001'; end if;
  if (p_period is null) = (p_ids is null) then
    raise exception 'REGULARIZE_TARGET_REQUIRED' using errcode = 'P0001';
  end if;
  select * into pa from settings where id = 1;
  if p_period is not null then
    select * into pe from periods where id = p_period;
    if pe.id is null then raise exception 'PERIOD_NOT_FOUND' using errcode = 'P0001'; end if;
    if pe.locked then raise exception 'PERIOD_LOCKED' using errcode = 'P0001'; end if;
  end if;
  perform set_config('app.context', 'regularize', true);

  return query
  with c as (
    select q.id, q.starts_at, q.ends_at,
           greatest(q.starts_at, ((q.starts_at at time zone pa.timezone)::date + pa.min_time)
                                 at time zone pa.timezone) as new_start,
           least(q.ends_at,      ((q.starts_at at time zone pa.timezone)::date + pa.max_time)
                                 at time zone pa.timezone) as new_end
    from shifts q
    where q.ends_at is not null                         -- open shifts are skipped
      and (p_ids is null or q.id = any(p_ids))
      and (p_period is null
           or (q.starts_at at time zone pa.timezone)::date between pe.start_date and pe.end_date)
  ), updated as (
    update shifts q set starts_at = c.new_start, ends_at = c.new_end
      from c
     where q.id = c.id and c.new_end > c.new_start
       and (c.starts_at, c.ends_at) is distinct from (c.new_start, c.new_end)
    returning q.id                                      -- locked period -> PERIOD_LOCKED, all undone
  )
  select (select count(*) from updated)::int,
         (select array_agg(c.id order by c.id) from c where c.new_end <= c.new_start);
end $$;

grant execute on function round_time(timestamptz, int)          to authenticated;  -- used by fn_* (invoker)
grant execute on function fn_totals(bigint)                     to authenticated;
grant execute on function fn_details(bigint)                    to authenticated;
grant execute on function regularize_shifts(bigint, bigint[])   to authenticated;
