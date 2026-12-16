-- T1.11 - Jobs and admin functions: nightly close, regularization,
-- pay periods, retention purge, profile RPCs.
begin;
select plan(31);

-- local date n days from today, and a local time on that day
create function pg_temp.d(n int) returns date language sql stable as $$
  select (now() at time zone 'America/Toronto')::date + n $$;
create function pg_temp.ts(n int, t time) returns timestamptz language sql stable as $$
  select (pg_temp.d(n) + t) at time zone 'America/Toronto' $$;
create function pg_temp.local_time(ts timestamptz) returns time language sql stable as $$
  select (ts at time zone 'America/Toronto')::time $$;
grant execute on function pg_temp.d(int), pg_temp.ts(int, time), pg_temp.local_time(timestamptz) to authenticated;

-- --- fixtures -----------------------------------------------------------------
insert into auth.users (id) values
  ('00000000-0000-4000-a000-0000000000a0'),   -- admin
  ('00000000-0000-4000-a000-0000000000a1'),   -- Ana
  ('00000000-0000-4000-a000-0000000000a2'),   -- Ben
  ('00000000-0000-4000-a000-0000000000a3');   -- Chloe
insert into positions (id, name) overriding system value values (9001, 'T Cashier');
insert into profiles (id, employee_number, first_name, last_name, role) values
  ('00000000-0000-4000-a000-0000000000a0', 'T-A0', 'Test', 'Admin', 'admin'),
  ('00000000-0000-4000-a000-0000000000a1', 'T-E1', 'Test', 'Ana',   'employee'),
  ('00000000-0000-4000-a000-0000000000a2', 'T-E2', 'Test', 'Ben',   'employee'),
  ('00000000-0000-4000-a000-0000000000a3', 'T-E3', 'Test', 'Chloe', 'employee');

-- ===========================================================================
-- Nightly close: past days, last_close_date reset = missed days to catch up
-- ===========================================================================
insert into assignments (id, employee_id, work_date, position_id, planned_start, planned_end) overriding system value values
  (9601, '00000000-0000-4000-a000-0000000000a1', pg_temp.d(-3), 9001, '09:00', '13:00'),  -- Ana: clocked, end forgotten
  (9602, '00000000-0000-4000-a000-0000000000a3', pg_temp.d(-3), 9001, '09:00', '13:00'),  -- Chloe: never came
  (9603, '00000000-0000-4000-a000-0000000000a3', pg_temp.d(-1), 9001, '09:00', '13:00');  -- Chloe: never came
set local app.context to 'clock';
insert into shifts (id, employee_id, position_id, starts_at, source) overriding system value values
  (9701, '00000000-0000-4000-a000-0000000000a1', 9001, pg_temp.ts(-3, '08:55'), 'clock'),  -- linked to 9601
  (9702, '00000000-0000-4000-a000-0000000000a2', 9001, pg_temp.ts(-2, '10:00'), 'clock');  -- unscheduled
set local app.context to '';
update settings set last_close_date = null;

select nightly_close();
select is(pg_temp.local_time((select ends_at from shifts where id = 9701)), '13:00'::time,
          'close: an open shift ends at the planned end of its assignment');
select is((select auto_closed from shifts where id = 9701), true, '... with the "end not clocked" warning');
select is(pg_temp.local_time((select ends_at from shifts where id = 9702)), '23:00'::time,
          'close: an open shift without assignment ends at max_time');
select is((select status from assignments where id = 9602), 'absent'::assignment_status,
          'close: an assignment without shift becomes absent');
select is((select status from assignments where id = 9603), 'absent'::assignment_status,
          'close: missed days are caught up in one pass');
select ok((select last_close_date >= pg_temp.d(-1) from settings), 'close: last_close_date is updated');

create temporary table audit_count as select count(*) as n from audit_log;
select nightly_close();
select is((select count(*) from audit_log), (select n from audit_count),
          'close: a second run the same day does nothing');

-- ===========================================================================
-- Regularization (D2) - June 2030, Toronto = -04
-- ===========================================================================
insert into periods (id, start_date, end_date) overriding system value values
  (9801, '2030-06-03', '2030-06-16'), (9802, '2030-07-01', '2030-07-14');
set local app.context to 'clock';
insert into shifts (id, employee_id, position_id, starts_at, ends_at, source) overriding system value values
  (9711, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-06-04 04:30-04', '2030-06-04 09:00-04', 'clock'),
  (9712, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-06-05 18:00-04', '2030-06-05 23:20-04', 'clock'),
  (9713, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-06-06 23:10-04', '2030-06-06 23:40-04', 'clock'),
  (9714, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-06-07 09:00-04', '2030-06-07 12:00-04', 'clock'),
  (9715, '00000000-0000-4000-a000-0000000000a2', 9001, '2030-07-02 22:00-04', '2030-07-02 23:30-04', 'clock'),
  (9716, '00000000-0000-4000-a000-0000000000a2', 9001, '2030-06-20 22:00-04', '2030-06-20 23:30-04', 'clock');
set local app.context to '';
update periods set locked = true where id = 9802;

set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a1","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select * from regularize_shifts(9801)$$, 'P0001', 'ACCESS_DENIED',
                 'regularize: admin only');

set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a0","role":"authenticated"}';
select throws_ok($$select * from regularize_shifts()$$, 'P0001', 'REGULARIZE_TARGET_REQUIRED',
                 'regularize: a target is required');
select throws_ok($$select * from regularize_shifts(9802)$$, 'P0001', 'PERIOD_LOCKED',
                 'regularize: refused on a locked period');
select results_eq($$select updated_count, out_of_range_ids from regularize_shifts(9801)$$,
                  $$values (2, array[9713::bigint])$$,
                  'regularize a period: 2 shifts changed, the one entirely out of range is listed');
select is(pg_temp.local_time((select starts_at from shifts where id = 9711)), '05:00'::time,
          'regularize: a start before min_time becomes min_time');
select is(pg_temp.local_time((select ends_at from shifts where id = 9712)), '23:00'::time,
          'regularize: an end after max_time becomes max_time');
select is(pg_temp.local_time((select starts_at from shifts where id = 9713)), '23:10'::time,
          'regularize: a shift entirely out of range is left as is');
select is((select (old_data ->> 'starts_at')::timestamptz from audit_log
            where table_name = 'shifts' and row_id = '9711' and action = 'UPDATE'),
          '2030-06-04 04:30-04'::timestamptz, 'regularize: the audit keeps the original hours');
select results_eq($$select updated_count from regularize_shifts(null, array[9716::bigint])$$,
                  $$values (1)$$, 'regularize a selection');

-- ===========================================================================
-- Pay periods (D11): current + next period of 14 days
-- ===========================================================================
reset role;
set local request.jwt.claims to '';
delete from periods;
update settings set period_anchor_date = pg_temp.d(-20);   -- current period: d(-6) .. d(7)

select is(ensure_periods(), 2, 'ensure_periods creates the current and the next period');
select results_eq($$select start_date, end_date from periods order by start_date$$,
                  $$values (pg_temp.d(-6), pg_temp.d(7)), (pg_temp.d(8), pg_temp.d(21))$$,
                  '... of 14 days each, aligned on the anchor');
select is(ensure_periods(), 0, 'a second call creates nothing');

delete from periods;
insert into periods (start_date, end_date) values (pg_temp.d(-6), pg_temp.d(0));
select is(ensure_periods(), 1, 'a slot already covered by hand is skipped');

update settings set period_anchor_date = null;
delete from periods;
select is(ensure_periods(), 0, 'no anchor date: no period is created');

set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a1","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select ensure_periods()$$, 'P0001', 'ACCESS_DENIED', 'ensure_periods: admin only');

-- ===========================================================================
-- Retention purge (D1): a locked period older than 3 years
-- ===========================================================================
reset role;
set local request.jwt.claims to '';
insert into periods (id, start_date, end_date) overriding system value values
  (9803, pg_temp.d(-1500), pg_temp.d(-1487)), (9804, '2030-08-01', '2030-08-14');
insert into assignments (id, employee_id, work_date, position_id, planned_start, planned_end) overriding system value values
  (9604, '00000000-0000-4000-a000-0000000000a1', pg_temp.d(-1490), 9001, '09:00', '13:00');
insert into shifts (id, employee_id, position_id, starts_at, ends_at, source) overriding system value values
  (9720, '00000000-0000-4000-a000-0000000000a1', 9001, pg_temp.ts(-1490, '09:00'), pg_temp.ts(-1490, '13:00'), 'manual'),
  (9721, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-08-05 09:00-04', '2030-08-05 12:00-04', 'manual');
update periods set locked = true where id in (9803, 9804);
insert into audit_log (table_name, row_id, action, created_at) values ('x', 'old', 'INSERT', now() - interval '1200 days');

select lives_ok($$select purge_retention()$$, 'the purge runs without error on a locked period');
-- the purge sets app.context = 'purge' for its transaction; here it is the
-- test's transaction, so reset it (in production the purge has its own)
set local app.context to '';
select is((select count(*) from shifts where id = 9720)::int, 0, 'purge: old shift deleted');
select is((select count(*) from assignments where id = 9604)::int, 0, 'purge: old assignment deleted');
select is((select count(*) from periods where id = 9803)::int, 0, 'purge: old period deleted');
select is((select count(*) from audit_log where row_id = 'old')::int, 0, 'purge: old audit rows deleted');
select is((select count(*) from audit_log where table_name = 'shifts' and row_id = '9720' and action = 'DELETE')::int, 0,
          'purge: the purged data is not copied back into the audit');
select throws_ok($$delete from shifts where id = 9721$$, 'P0001', 'PERIOD_LOCKED',
                 'outside the purge, a shift of a locked period cannot be deleted');

-- ===========================================================================
-- Profile RPCs (D4): the audit names the admin; the last admin is protected
-- ===========================================================================
update profiles set active = false where role = 'admin' and id <> '00000000-0000-4000-a000-0000000000a0';
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a0","role":"authenticated"}';
set local role authenticated;
select admin_update_profile('00000000-0000-4000-a000-0000000000a1', '{"first_name":"Anna"}');
select is((select created_by from audit_log
            where table_name = 'profiles' and row_id = '00000000-0000-4000-a000-0000000000a1' and action = 'UPDATE'
            order by id desc limit 1),
          '00000000-0000-4000-a000-0000000000a0'::uuid, 'the audit of a profile change names the admin');
select throws_ok($$select admin_update_profile('00000000-0000-4000-a000-0000000000a0', '{"role":"employee"}')$$,
                 'P0001', 'LAST_ADMIN', 'the last active admin cannot be demoted');

select * from finish();
rollback;
