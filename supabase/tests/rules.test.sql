-- T1.11 - shifts_rules / shifts_delete triggers, clocking, period locking.
begin;
select plan(30);

-- --- fixtures (Toronto: -05 in winter, -04 in summer) -----------------------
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
insert into periods (id, start_date, end_date) overriding system value values
  (9301, '2030-01-01', '2030-01-14'),     -- locked below
  (9302, '2030-04-01', '2030-04-14');     -- for lock_period

set local app.context to 'clock';         -- system writes, like live clock-ins
insert into shifts (id, employee_id, position_id, starts_at, ends_at, source, status, auto_closed)
overriding system value values
  (9101, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-02-12 09:00-05', '2030-02-12 12:00-05', 'clock', 'approved', false),
  (9102, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-02-13 04:30-05', '2030-02-13 09:00-05', 'clock', 'submitted', false),
  (9103, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-02-14 09:00-05', '2030-02-14 23:00-05', 'clock', 'submitted', true),
  (9104, '00000000-0000-4000-a000-0000000000a2', 9001, '2030-01-05 09:00-05', '2030-01-05 12:00-05', 'clock', 'approved', false),
  (9106, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-01-07 09:00-05', '2030-01-07 12:00-05', 'clock', 'approved', false);
set local app.context to '';
update periods set locked = true where id = 9301;

-- --- as Ana -----------------------------------------------------------------
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a1","role":"authenticated"}';
set local role authenticated;

select throws_ok(
  $$insert into shifts (employee_id, position_id, starts_at, ends_at, source)
    values (auth.uid(), 9001, '2030-02-15 04:30-05', '2030-02-15 08:00-05', 'manual')$$,
  'P0001', 'SHIFT_OUT_OF_RANGE', 'manual entry before min_time is refused');
select lives_ok($$update shifts set note = 'forgot my badge' where id = 9102$$,
                'the note of an out-of-range clocked shift can change (bounds untouched)');
select throws_ok(
  $$insert into shifts (employee_id, position_id, starts_at, ends_at, source)
    values (auth.uid(), 9002, '2030-02-15 09:00-05', '2030-02-15 10:00-05', 'manual')$$,
  'P0001', 'POSITION_INACTIVE', 'a shift on an inactive position is refused');
select throws_ok($$update shifts set position_id = 9002 where id = 9102$$,
  'P0001', 'POSITION_INACTIVE', 'moving a shift to an inactive position is refused');

update shifts set ends_at = '2030-02-14 17:00-05' where id = 9103;
select is((select auto_closed from shifts where id = 9103), false, 'correcting an auto-closed end clears the warning');
select is((select source from shifts where id = 9103), 'manual'::shift_source, '... and the source becomes manual');

select throws_ok(
  $$insert into shifts (employee_id, position_id, starts_at, ends_at, source)
    values (auth.uid(), 9001, '2030-02-15 22:00-05', '2030-02-16 01:00-05', 'manual')$$,
  'P0001', 'SHIFT_CROSSES_MIDNIGHT', 'a shift crossing midnight is refused');

select lives_ok(
  $$insert into shifts (id, employee_id, position_id, starts_at, source) overriding system value
    values (9107, auth.uid(), 9001, '2030-02-20 09:00-05', 'manual')$$,
  'an open shift can be entered');
select throws_ok(
  $$insert into shifts (employee_id, position_id, starts_at, source)
    values (auth.uid(), 9001, '2030-02-21 09:00-05', 'manual')$$,
  '23505', null, 'a second open shift is refused (SHIFT_ALREADY_OPEN)');
select throws_ok(
  $$insert into shifts (employee_id, position_id, starts_at, ends_at, source)
    values (auth.uid(), 9001, '2030-02-22 12:00-05', '2030-02-22 11:00-05', 'manual')$$,
  '23514', null, 'an end before the start is refused (END_BEFORE_START)');

select throws_ok(
  $$insert into shifts (employee_id, position_id, starts_at, ends_at, source)
    values (auth.uid(), 9001, '2030-01-06 09:00-05', '2030-01-06 10:00-05', 'manual')$$,
  'P0001', 'PERIOD_LOCKED', 'employee: no insert in a locked period');
select throws_ok($$update shifts set note = 'x' where id = 9106$$,
  'P0001', 'PERIOD_LOCKED', 'employee: no update in a locked period');
select throws_ok($$delete from shifts where id = 9106$$,
  'P0001', 'PERIOD_LOCKED', 'employee: no delete in a locked period');
select throws_ok(
  $$update shifts set starts_at = '2030-02-25 09:00-05', ends_at = '2030-02-25 12:00-05' where id = 9106$$,
  'P0001', 'PERIOD_LOCKED', 'a shift cannot be moved out of a locked period');

select throws_ok($$update shifts set status = 'approved' where id = 9102$$,
  'P0001', 'APPROVAL_FORBIDDEN', 'an employee cannot approve a shift');
update shifts set ends_at = '2030-02-12 11:00-05' where id = 9101;
select is((select status from shifts where id = 9101), 'submitted'::shift_status,
          'an approved shift edited by the employee goes back to submitted');
select is((select source from shifts where id = 9101), 'manual'::shift_source,
          'changing the hours of a clocked shift makes it manual');

-- --- live clocking outside the allowed range (as Ben) ------------------------
reset role;
set local request.jwt.claims to '';
update settings set min_time = '23:59', max_time = '23:59:30';   -- now() is out of range
update shifts set ends_at = '2030-02-20 12:00-05' where id = 9107; -- close Ana's open shift

set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a2","role":"authenticated"}';
set local role authenticated;
select lives_ok($$select clock_in(9001)$$, 'clock_in is accepted outside the allowed range');
select is((select source from shifts where employee_id = auth.uid() and ends_at is null), 'clock'::shift_source,
          'clock_in creates a clock shift');

-- same transaction = same now(): move the start back so that ends_at > starts_at
reset role;
set local request.jwt.claims to '';
set local app.context to 'close';
update shifts set starts_at = starts_at - interval '1 second'
 where employee_id = '00000000-0000-4000-a000-0000000000a2' and ends_at is null;
set local app.context to '';
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a2","role":"authenticated"}';
set local role authenticated;
select lives_ok($$select clock_out()$$, 'clock_out is accepted outside the allowed range');
select is((select source from shifts where employee_id = auth.uid() and starts_at > '2026-01-01' and starts_at < '2030-01-01'),
          'clock'::shift_source, 'clock_out keeps the clock source');
select throws_ok($$select clock_out()$$, 'P0001', 'NO_OPEN_SHIFT', 'clock_out without an open shift');

-- --- admin and locked periods ------------------------------------------------
reset role;
set local request.jwt.claims to '';
update settings set min_time = '05:00', max_time = '23:00';
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a0","role":"authenticated"}';
set local role authenticated;

select throws_ok(
  $$insert into shifts (employee_id, position_id, starts_at, ends_at, source)
    values ('00000000-0000-4000-a000-0000000000a2', 9001, '2030-01-06 09:00-05', '2030-01-06 10:00-05', 'admin')$$,
  'P0001', 'PERIOD_LOCKED', 'admin: no insert in a locked period');
select throws_ok($$update shifts set note = 'x' where id = 9104$$,
  'P0001', 'PERIOD_LOCKED', 'admin: no update in a locked period');
select throws_ok($$delete from shifts where id = 9104$$,
  'P0001', 'PERIOD_LOCKED', 'admin: no delete in a locked period');

-- --- lock_period: open shift, then conflict, then unapproved -----------------
insert into shifts (id, employee_id, position_id, starts_at, ends_at, source) overriding system value values
  (9110, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-04-02 09:00-04', '2030-04-02 12:00-04', 'admin'),
  (9111, '00000000-0000-4000-a000-0000000000a2', 9001, '2030-04-02 11:00-04', '2030-04-02 14:00-04', 'admin');
insert into shifts (id, employee_id, position_id, starts_at, source) overriding system value values
  (9112, '00000000-0000-4000-a000-0000000000a0', 9001, '2030-04-03 09:00-04', 'admin');

select throws_ok($$select lock_period(9302)$$, 'P0001', 'PERIOD_HAS_OPEN_SHIFTS', 'lock refused: open shift');
update shifts set ends_at = '2030-04-03 12:00-04' where id = 9112;
select throws_ok($$select lock_period(9302)$$, 'P0001', 'PERIOD_HAS_CONFLICTS', 'lock refused: conflict');
select accept_conflict(9111, 9110, 'handover');
select throws_ok($$select lock_period(9302)$$, 'P0001', 'PERIOD_HAS_UNAPPROVED', 'lock refused: unapproved shifts');
select lives_ok($$select lock_period(9302, true)$$, 'lock with "approve remaining"');
select is((select count(*) from shifts
            where starts_at >= '2030-04-01 00:00-04' and starts_at < '2030-04-15 00:00-04' and status = 'submitted')::int,
          0, 'the remaining shifts were approved by the lock');

select * from finish();
rollback;
