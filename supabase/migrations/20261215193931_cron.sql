-- T1.9 - Scheduled jobs: nightly close (D5), pay periods (D11), retention purge (D1).
-- pg_cron runs in UTC: the nightly close runs every 15 minutes and decides by
-- itself, in local time, whether it is time to act.

create extension if not exists pg_cron with schema pg_catalog;

-- ===========================================================================
-- ensure_periods (D11): keeps the current pay period and the next one
-- ===========================================================================
create function ensure_periods() returns int
language plpgsql security definer set search_path = public as $$
declare
  pa      settings;
  v_today date;
  v_start date;
  v_end   date;
  v_added int := 0;
begin
  if auth.uid() is not null and not is_admin() then
    raise exception 'ACCESS_DENIED' using errcode = 'P0001';
  end if;
  select * into pa from settings where id = 1;
  if pa.period_anchor_date is null then
    return 0;                                   -- generation not set up yet
  end if;
  v_today := (now() at time zone pa.timezone)::date;
  -- start of the period containing today (the anchor itself if it is still in the future)
  v_start := pa.period_anchor_date
           + greatest(0, (v_today - pa.period_anchor_date) / pa.period_length_days)
             * pa.period_length_days;
  for i in 1..2 loop                            -- current period, then the next one
    v_end := v_start + pa.period_length_days - 1;
    if not exists (select 1 from periods
                    where daterange(start_date, end_date, '[]') && daterange(v_start, v_end, '[]')) then
      insert into periods (start_date, end_date) values (v_start, v_end);
      v_added := v_added + 1;
    end if;                                     -- a period entered by hand wins: slot skipped
    v_start := v_end + 1;
  end loop;
  return v_added;
end $$;

grant execute on function ensure_periods() to authenticated;   -- "Generate next periods" button

-- ===========================================================================
-- nightly_close (D5): once a day, at max_time + 30 min (23:45 at the latest)
--   1. open shifts -> end = planned end of the assignment, else max_time;
--      auto_closed = true ("End not clocked" warning)
--   2. assignments still scheduled with no shift -> absent
-- Missed days are caught up through last_close_date.
-- ===========================================================================
create function nightly_close() returns void
language plpgsql security definer set search_path = public as $$
declare
  pa          settings;
  v_local     timestamp;
  v_threshold time;
  v_day       date;                       -- last day to close
begin
  select * into pa from settings where id = 1 for update;   -- prevents two concurrent runs
  v_local := now() at time zone pa.timezone;
  v_threshold := case when pa.max_time >= time '23:15' then time '23:45'
                      else pa.max_time + interval '30 minutes' end;
  v_day := case when v_local::time >= v_threshold then v_local::date else v_local::date - 1 end;
  if pa.last_close_date is not null and pa.last_close_date >= v_day then
    return;                                                 -- already done
  end if;
  perform set_config('app.context', 'close', true);

  -- 1. Missing clock-outs: planned end of the assignment, else max_time (catches up missed days)
  update shifts q
     set ends_at = least(
                   greatest(
                     ((q.starts_at at time zone pa.timezone)::date
                       + coalesce((select a.planned_end from assignments a where a.id = q.assignment_id),
                                  pa.max_time)) at time zone pa.timezone,
                     q.starts_at + interval '1 minute'),    -- late clock-in: admin must correct it
                   -- never past the end of the local day (SHIFT_CROSSES_MIDNIGHT would
                   -- make the whole close fail)
                   ((q.starts_at at time zone pa.timezone)::date + time '23:59:59') at time zone pa.timezone),
         auto_closed = true
   where q.ends_at is null
     and (q.starts_at at time zone pa.timezone)::date <= v_day;

  -- 2. Absences: assignments still scheduled, with no shift, up to the closed day
  update assignments a set status = 'absent'
   where a.status = 'scheduled' and a.work_date <= v_day
     and not exists (select 1 from shifts q where q.assignment_id = a.id);

  perform ensure_periods();                                 -- D11: current and next pay period
  update settings set last_close_date = v_day where id = 1;
end $$;

-- ===========================================================================
-- purge_retention (D1): deletes what is older than retention_days (3 years),
-- only inside locked periods, plus the old audit rows.
-- ===========================================================================
create function purge_retention() returns void
language plpgsql security definer set search_path = public as $$
declare pa settings; v_limit date;
begin
  select * into pa from settings where id = 1;
  v_limit := (now() at time zone pa.timezone)::date - pa.retention_days;   -- 1095 days by default
  perform set_config('app.context', 'purge', true);   -- otherwise shifts_delete refuses

  delete from shifts q using periods pe
   where pe.locked and pe.end_date < v_limit
     and (q.starts_at at time zone pa.timezone)::date between pe.start_date and pe.end_date;

  delete from assignments a using periods pe
   where pe.locked and pe.end_date < v_limit
     and a.work_date between pe.start_date and pe.end_date;

  delete from periods pe
   where pe.locked and pe.end_date < v_limit;

  delete from audit_log where created_at < now() - make_interval(days => pa.retention_days);
end $$;

-- ===========================================================================
-- Schedules (UTC). nightly_close and purge_retention are not granted to any
-- client role: only pg_cron (postgres) runs them.
-- ===========================================================================
select cron.schedule('nightly-close', '*/15 * * * *', $$select public.nightly_close()$$);
-- 08:00 UTC = 03:00 in Toronto in winter (04:00 in summer)
select cron.schedule('purge-retention', '0 8 * * *', $$select public.purge_retention()$$);
