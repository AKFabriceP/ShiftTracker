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
