-- T1.8 - Planned schedule rules: shift templates and assignments (D5 to D7).
-- Tables were created in the schema migration (shifts.assignment_id references them).

-- ===========================================================================
-- assignments_rules
--   1. created from a template: position and hours are copied (the client only
--      sends employee_id, work_date, template_id)
--   2. active position, planned hours inside min_time - max_time
--   3. past days untouchable, except a status change (shift linked, nightly
--      close), the purge, and writes with no signed-in user (seed, SQL console)
-- ===========================================================================
create function trg_assignments_rules() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  pa      settings;
  v_today date;
  v_ctx   text := coalesce(current_setting('app.context', true), '');
begin
  if v_ctx = 'purge' then return coalesce(new, old); end if;
  select * into pa from settings where id = 1;
  v_today := (now() at time zone pa.timezone)::date;

  if tg_op = 'DELETE' then
    if old.work_date < v_today and auth.uid() is not null then
      raise exception 'ASSIGNMENT_IN_PAST' using errcode = 'P0001';
    end if;
    return old;
  end if;

  -- only the status (or the note) changes: always allowed
  if tg_op = 'UPDATE'
     and (new.employee_id, new.work_date, new.template_id, new.position_id, new.planned_start, new.planned_end)
         is not distinct from
         (old.employee_id, old.work_date, old.template_id, old.position_id, old.planned_start, old.planned_end) then
    return new;
  end if;
  if (new.work_date < v_today or (tg_op = 'UPDATE' and old.work_date < v_today))
     and auth.uid() is not null then
    raise exception 'ASSIGNMENT_IN_PAST' using errcode = 'P0001';
  end if;

  -- copy from the template on insert, or when the template is changed
  if new.template_id is not null
     and (tg_op = 'INSERT' or new.template_id is distinct from old.template_id) then
    select m.position_id, m.start_time, m.end_time
      into new.position_id, new.planned_start, new.planned_end
      from shift_templates m where m.id = new.template_id and m.active;
    if not found then raise exception 'TEMPLATE_INACTIVE' using errcode = 'P0001'; end if;
  end if;

  if not exists (select 1 from positions where id = new.position_id and active) then
    raise exception 'POSITION_INACTIVE' using errcode = 'P0001';
  end if;
  if new.planned_start < pa.min_time or new.planned_end > pa.max_time then
    raise exception 'SHIFT_OUT_OF_RANGE' using errcode = 'P0001';
  end if;
  return new;                                -- overlap: assignments_overlap (23P01)
end $$;

create trigger assignments_rules before insert or update or delete on assignments
for each row execute function trg_assignments_rules();

-- ===========================================================================
-- templates_rules: active position and hours inside the allowed range
-- ===========================================================================
create function trg_templates_rules() returns trigger
language plpgsql security definer set search_path = public as $$
declare pa settings;
begin
  if tg_op = 'UPDATE'
     and (new.position_id, new.start_time, new.end_time)
         is not distinct from (old.position_id, old.start_time, old.end_time) then
    return new;                              -- name or active flag only
  end if;
  select * into pa from settings where id = 1;
  if not exists (select 1 from positions where id = new.position_id and active) then
    raise exception 'POSITION_INACTIVE' using errcode = 'P0001';
  end if;
  if new.start_time < pa.min_time or new.end_time > pa.max_time then
    raise exception 'SHIFT_OUT_OF_RANGE' using errcode = 'P0001';
  end if;
  return new;
end $$;

create trigger templates_rules before insert or update on shift_templates
for each row execute function trg_templates_rules();

-- ===========================================================================
-- templates_propagation (D6): a template change updates only the FUTURE
-- assignments (work_date > today) still 'scheduled'; today and the past keep
-- the hours that were planned. An overlap created by the propagation makes
-- the whole template change fail (ASSIGNMENT_OVERLAP).
-- ===========================================================================
create function trg_templates_propagation() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (new.position_id, new.start_time, new.end_time)
     is distinct from (old.position_id, old.start_time, old.end_time) then
    update assignments a
       set position_id = new.position_id, planned_start = new.start_time, planned_end = new.end_time
     where a.template_id = new.id
       and a.status = 'scheduled'
       and a.work_date > (now() at time zone (select timezone from settings where id = 1))::date;
  end if;
  return null;
end $$;

create trigger templates_propagation after update on shift_templates
for each row execute function trg_templates_propagation();
