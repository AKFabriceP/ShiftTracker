-- T1.11 - v_conflicts, accept_conflict, rounding and totals.
begin;
select plan(16);

-- --- fixtures (May 2030, Toronto = -04) -------------------------------------
insert into auth.users (id) values
  ('00000000-0000-4000-a000-0000000000a0'),   -- admin
  ('00000000-0000-4000-a000-0000000000a1'),   -- Ana
  ('00000000-0000-4000-a000-0000000000a2');   -- Ben
insert into positions (id, name) overriding system value values (9001, 'T Cashier'), (9003, 'T Cook');
insert into profiles (id, employee_number, first_name, last_name, role) values
  ('00000000-0000-4000-a000-0000000000a0', 'T-A0', 'Test', 'Admin', 'admin'),
  ('00000000-0000-4000-a000-0000000000a1', 'T-E1', 'Test', 'Ana',   'employee'),
  ('00000000-0000-4000-a000-0000000000a2', 'T-E2', 'Test', 'Ben',   'employee');
insert into periods (id, start_date, end_date) overriding system value values (9302, '2030-05-04', '2030-05-17');

insert into shifts (id, employee_id, position_id, starts_at, ends_at, source) overriding system value values
  -- position conflict: Ana and Ben on Cashier (Ana: 08:58-13:07, raw 4.15 h, for the rounding)
  (9201, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-05-06 08:58-04', '2030-05-06 13:07-04', 'manual'),
  (9202, '00000000-0000-4000-a000-0000000000a2', 9001, '2030-05-06 12:00-04', '2030-05-06 16:00-04', 'manual'),
  -- employee conflict: Ben on two positions at the same time
  (9203, '00000000-0000-4000-a000-0000000000a2', 9001, '2030-05-07 09:00-04', '2030-05-07 12:00-04', 'manual'),
  (9204, '00000000-0000-4000-a000-0000000000a2', 9003, '2030-05-07 11:00-04', '2030-05-07 14:00-04', 'manual'),
  -- a later shift of Ben on Cook (conflicts with Ana's open shift below)
  (9206, '00000000-0000-4000-a000-0000000000a2', 9003, '2030-05-09 09:00-04', '2030-05-09 10:00-04', 'manual');
-- Ana's open shift on Cook: an open shift reaches infinity
insert into shifts (id, employee_id, position_id, starts_at, source) overriding system value values
  (9205, '00000000-0000-4000-a000-0000000000a1', 9003, '2030-05-08 09:00-04', 'manual');

-- --- v_conflicts ------------------------------------------------------------
select is((select count(*) from v_conflicts where type = 'position' and shift_a = 9201 and shift_b = 9202)::int, 1,
          'two employees on the same position at the same time: 1 position conflict');
select is((select count(*) from v_conflicts where type = 'employee' and shift_a = 9203 and shift_b = 9204)::int, 1,
          'one employee with two overlapping shifts: 1 employee conflict');
select is((select count(*) from v_conflicts where shift_a = 9205 and shift_b = 9206)::int, 1,
          'an open shift conflicts with a later shift on the same position');

set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a0","role":"authenticated"}';
set local role authenticated;
select throws_ok($$select accept_conflict(9201, 9202, '  ')$$, 'P0001', 'CONFLICT_NOTE_REQUIRED',
                 'accepting a conflict needs a note');
select lives_ok($$select accept_conflict(9202, 9201, 'handover')$$, 'accept a conflict (ids in any order)');
select is((select count(*) from v_conflicts where shift_a = 9201 and shift_b = 9202)::int, 0,
          'an accepted conflict disappears from v_conflicts');

-- --- rounding -----------------------------------------------------------------
select is(round_time('2030-05-06 07:58-04', 0), '2030-05-06 07:58-04'::timestamptz, 'round_time 0 min: unchanged');
select is(round_time('2030-05-06 07:58-04', 5), '2030-05-06 08:00-04'::timestamptz, 'round_time 5 min: 07:58 -> 08:00');
select is(round_time('2030-05-06 07:52-04', 15), '2030-05-06 07:45-04'::timestamptz, 'round_time 15 min: 07:52 -> 07:45');
select is(round_time('2030-05-06 08:07:30-04', 15), '2030-05-06 08:15-04'::timestamptz, 'round_time 15 min: half rounds up');

select is((select hours from fn_totals(9302) where employee_number = 'T-E1'), 4.15,
          'fn_totals, rounding 0: 08:58-13:07 = 4.15 h');
select is((select open_count from fn_totals(9302) where employee_number = 'T-E1'), 1,
          'fn_totals counts the open shift (no hours)');

reset role;
update settings set rounding_minutes = 5;
set local role authenticated;
select is((select hours from fn_totals(9302) where employee_number = 'T-E1'), 4.08,
          'fn_totals, rounding 5: 09:00-13:05 = 4.08 h');

reset role;
update settings set rounding_minutes = 15;
set local role authenticated;
select is((select hours from fn_totals(9302) where employee_number = 'T-E1'), 4.00,
          'fn_totals, rounding 15: 09:00-13:00 = 4.00 h');

-- frozen rounding: the period keeps 15 min after the setting changes
reset role;
update periods set locked = true, frozen_rounding = 15 where id = 9302;
update settings set rounding_minutes = 0;
set local role authenticated;
select is((select hours from fn_totals(9302) where employee_number = 'T-E1'), 4.00,
          'a locked period keeps its frozen rounding');

set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a1","role":"authenticated"}';
select throws_ok($$select * from fn_totals(9302)$$, 'P0001', 'ACCESS_DENIED', 'fn_totals is admin only');

select * from finish();
rollback;
