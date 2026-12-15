-- T1.2 - Views: v_shifts (display) and v_conflicts (unresolved overlaps).
-- Both use security_invoker: the caller's RLS on shifts applies through them,
-- so an employee only sees their own shifts and their own overlaps.

-- ---------------------------------------------------------------------------
-- v_shifts: everything the shift lists need, in one query
-- ---------------------------------------------------------------------------
create view v_shifts with (security_invoker = true) as
select q.*,
       p.employee_number, p.first_name, p.last_name,
       po.name as position_name,
       (q.starts_at at time zone pa.timezone)::date as local_date,
       case when q.ends_at is null then null
            else extract(epoch from q.ends_at - q.starts_at) / 3600.0 end as raw_hours,
       a.planned_start, a.planned_end,
       (q.assignment_id is null) as unscheduled,
       -- an open shift is out of range only if its start is
       ((q.starts_at at time zone pa.timezone)::time < pa.min_time
        or coalesce((q.ends_at at time zone pa.timezone)::time > pa.max_time, false)) as out_of_range
from shifts q
join profiles p   on p.id = q.employee_id
join positions po on po.id = q.position_id
left join assignments a on a.id = q.assignment_id
cross join settings pa;

-- ---------------------------------------------------------------------------
-- v_conflicts: overlapping shifts not accepted by an admin
--   position: two employees on the same position at the same time
--   employee: two shifts of the same employee that overlap
-- ---------------------------------------------------------------------------
create view v_conflicts with (security_invoker = true) as
select 'position' as type, a.id as shift_a, b.id as shift_b,
       a.position_id, greatest(a.starts_at, b.starts_at) as overlap_start
from shifts a
join shifts b on b.position_id = a.position_id
             and b.employee_id <> a.employee_id
             and a.id < b.id
             and a.time_range && b.time_range
where not exists (select 1 from accepted_conflicts c
                  where c.shift_a = a.id and c.shift_b = b.id)
union all
select 'employee', a.id, b.id, a.position_id, greatest(a.starts_at, b.starts_at)
from shifts a
join shifts b on b.employee_id = a.employee_id
             and a.id < b.id
             and a.time_range && b.time_range
where not exists (select 1 from accepted_conflicts c
                  where c.shift_a = a.id and c.shift_b = b.id);
