-- T1.11 - Planned schedule: templates, assignments, propagation, linking (D5-D7).
-- Dates are relative to today (local time): the past-day rules depend on it.
begin;
select plan(20);

-- local date n days from today
create function pg_temp.d(n int) returns date language sql stable as $$
  select (now() at time zone 'America/Toronto')::date + n $$;
grant execute on function pg_temp.d(int) to authenticated;

-- --- fixtures -----------------------------------------------------------------
insert into auth.users (id) values
  ('00000000-0000-4000-a000-0000000000a0'),   -- admin
  ('00000000-0000-4000-a000-0000000000a1'),   -- Ana
  ('00000000-0000-4000-a000-0000000000a2');   -- Ben
insert into positions (id, name, active) overriding system value values
  (9001, 'T Cashier', true), (9002, 'T Closed', false);
insert into profiles (id, employee_number, first_name, last_name, role) values
  ('00000000-0000-4000-a000-0000000000a0', 'T-A0', 'Test', 'Admin', 'admin'),
  ('00000000-0000-4000-a000-0000000000a1', 'T-E1', 'Test', 'Ana',   'employee'),
  ('00000000-0000-4000-a000-0000000000a2', 'T-E2', 'Test', 'Ben',   'employee');
insert into shift_templates (id, name, position_id, start_time, end_time) overriding system value values
  (9401, 'T Morning', 9001, '07:00', '15:00');
-- a past assignment, written by the system (no signed-in user: allowed)
insert into assignments (id, employee_id, work_date, template_id) overriding system value values
  (9503, '00000000-0000-4000-a000-0000000000a1', pg_temp.d(-2), 9401);

-- --- as admin -----------------------------------------------------------------
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a0","role":"authenticated"}';
set local role authenticated;

insert into assignments (id, employee_id, work_date, template_id) overriding system value values
  (9501, '00000000-0000-4000-a000-0000000000a1', pg_temp.d(3), 9401),
  (9502, '00000000-0000-4000-a000-0000000000a1', pg_temp.d(0), 9401);
select is((select position_id || ' ' || planned_start || '-' || planned_end from assignments where id = 9501),
          '9001 07:00:00-15:00:00', 'an assignment copies the position and hours of its template');

select throws_ok(
  $$insert into assignments (employee_id, work_date, template_id)
    values ('00000000-0000-4000-a000-0000000000a1', pg_temp.d(-1), 9401)$$,
  'P0001', 'ASSIGNMENT_IN_PAST', 'no assignment created on a past day');
select throws_ok($$update assignments set planned_end = '14:00' where id = 9503$$,
  'P0001', 'ASSIGNMENT_IN_PAST', 'the hours of a past assignment cannot change');
select lives_ok($$update assignments set status = 'absent' where id = 9503$$,
  'the status of a past assignment can change');
select throws_ok($$delete from assignments where id = 9503$$,
  'P0001', 'ASSIGNMENT_IN_PAST', 'a past assignment cannot be deleted');

select throws_ok(
  $$insert into assignments (employee_id, work_date, position_id, planned_start, planned_end)
    values ('00000000-0000-4000-a000-0000000000a1', pg_temp.d(3), 9001, '10:00', '12:00')$$,
  '23P01', null, 'two overlapping assignments for one employee are refused (assignments_overlap)');
select throws_ok(
  $$insert into assignments (employee_id, work_date, position_id, planned_start, planned_end)
    values ('00000000-0000-4000-a000-0000000000a2', pg_temp.d(4), 9002, '09:00', '12:00')$$,
  'P0001', 'POSITION_INACTIVE', 'no assignment on an inactive position');
select throws_ok(
  $$insert into assignments (employee_id, work_date, position_id, planned_start, planned_end)
    values ('00000000-0000-4000-a000-0000000000a2', pg_temp.d(4), 9001, '04:00', '08:00')$$,
  'P0001', 'SHIFT_OUT_OF_RANGE', 'no assignment outside the allowed range');

-- template change (D6): only future assignments follow
update shift_templates set start_time = '08:00', end_time = '14:00' where id = 9401;
select is((select planned_start || '-' || planned_end from assignments where id = 9501),
          '08:00:00-14:00:00', 'a template change updates future assignments');
select is((select planned_start || '-' || planned_end from assignments where id = 9502),
          '07:00:00-15:00:00', '... but not today''s');
select is((select planned_start || '-' || planned_end from assignments where id = 9503),
          '07:00:00-15:00:00', '... nor past ones');

-- a propagation that would create an overlap makes the template change fail
insert into assignments (employee_id, work_date, position_id, planned_start, planned_end)
values ('00000000-0000-4000-a000-0000000000a1', pg_temp.d(3), 9001, '14:30', '18:00');
select throws_ok($$update shift_templates set end_time = '15:00' where id = 9401$$,
  '23P01', null, 'a template change creating an overlap is refused as a whole');

select throws_ok(
  $$insert into shift_templates (name, position_id, start_time, end_time) values ('T Old', 9002, '09:00', '12:00')$$,
  'P0001', 'POSITION_INACTIVE', 'no template on an inactive position');
update shift_templates set active = false where id = 9401;
select throws_ok(
  $$insert into assignments (employee_id, work_date, template_id)
    values ('00000000-0000-4000-a000-0000000000a2', pg_temp.d(5), 9401)$$,
  'P0001', 'TEMPLATE_INACTIVE', 'no assignment from an inactive template');

-- two assignments for Ben today: 09:00-13:00 and 15:00-19:00
insert into assignments (id, employee_id, work_date, position_id, planned_start, planned_end) overriding system value values
  (9504, '00000000-0000-4000-a000-0000000000a2', pg_temp.d(0), 9001, '09:00', '13:00'),
  (9505, '00000000-0000-4000-a000-0000000000a2', pg_temp.d(0), 9001, '15:00', '19:00');

-- --- as Ben: linking -----------------------------------------------------------
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a2","role":"authenticated"}';
insert into shifts (id, employee_id, position_id, starts_at, ends_at, source) overriding system value
values (9601, auth.uid(), 9001,
        (pg_temp.d(0) + time '14:40') at time zone 'America/Toronto',
        (pg_temp.d(0) + time '19:00') at time zone 'America/Toronto', 'manual');
select is((select assignment_id from shifts where id = 9601), 9505::bigint,
          'a shift is linked to the assignment of the day with the closest planned start');
select is((select status from assignments where id = 9505), 'clocked'::assignment_status,
          '... which becomes clocked');

insert into shifts (id, employee_id, position_id, starts_at, ends_at, source) overriding system value
values (9602, auth.uid(), 9001,
        (pg_temp.d(-5) + time '09:00') at time zone 'America/Toronto',
        (pg_temp.d(-5) + time '12:00') at time zone 'America/Toronto', 'manual');
select is((select assignment_id from shifts where id = 9602), null::bigint, 'a shift without assignment is not linked');
select is((select unscheduled from v_shifts where id = 9602), true, '... and shows as unscheduled');

delete from shifts where id = 9601;
select is((select status from assignments where id = 9505), 'scheduled'::assignment_status,
          'deleting the linked shift puts the assignment back to scheduled');

select is((select count(*) from assignments where employee_id <> auth.uid())::int, 0,
          'an employee only sees their own assignments');

select * from finish();
rollback;
