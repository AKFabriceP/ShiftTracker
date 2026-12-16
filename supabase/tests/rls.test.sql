-- T1.11 - Row level security and function rights.
-- Every test file runs in a transaction that is rolled back.
begin;
select plan(23);

-- --- fixtures ---------------------------------------------------------------
insert into auth.users (id) values
  ('00000000-0000-4000-a000-0000000000a0'),   -- admin
  ('00000000-0000-4000-a000-0000000000a1'),   -- Ana (employee)
  ('00000000-0000-4000-a000-0000000000a2');   -- Ben (employee)
insert into positions (id, name) overriding system value values (9001, 'T Cashier');
insert into profiles (id, employee_number, first_name, last_name, role) values
  ('00000000-0000-4000-a000-0000000000a0', 'T-A0', 'Test', 'Admin', 'admin'),
  ('00000000-0000-4000-a000-0000000000a1', 'T-E1', 'Test', 'Ana',   'employee'),
  ('00000000-0000-4000-a000-0000000000a2', 'T-E2', 'Test', 'Ben',   'employee');
insert into shifts (id, employee_id, position_id, starts_at, ends_at, source) overriding system value values
  (9101, '00000000-0000-4000-a000-0000000000a1', 9001, '2030-02-12 09:00-05', '2030-02-12 12:00-05', 'manual'),
  (9102, '00000000-0000-4000-a000-0000000000a2', 9001, '2030-02-12 11:00-05', '2030-02-12 16:00-05', 'manual');
insert into accepted_conflicts (shift_a, shift_b, note, created_by)
values (9101, 9102, 'handover', '00000000-0000-4000-a000-0000000000a0');
insert into assignments (id, employee_id, work_date, position_id, planned_start, planned_end) overriding system value values
  (9201, '00000000-0000-4000-a000-0000000000a2', (now() at time zone 'America/Toronto')::date + 5, 9001, '09:00', '12:00');

select is((select count(*) from pg_tables where schemaname = 'public' and rowsecurity)::int, 9,
          'RLS is enabled on the 9 tables');

-- --- as Ana (employee) ------------------------------------------------------
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a1","role":"authenticated"}';
set local role authenticated;

select is((select count(*) from shifts where employee_id <> auth.uid())::int, 0,
          'an employee cannot see other employees'' shifts');
select is((select count(*) from v_shifts where employee_id <> auth.uid())::int, 0,
          'v_shifts applies the same RLS');
select is((select count(*) from profiles where id <> auth.uid())::int, 0,
          'an employee only sees their own profile');

insert into shifts (employee_id, position_id, starts_at, ends_at, source)
values ('00000000-0000-4000-a000-0000000000a2', 9001, '2030-02-13 09:00-05', '2030-02-13 10:00-05', 'manual');
select is((select employee_id from shifts where starts_at = '2030-02-13 09:00-05'),
          '00000000-0000-4000-a000-0000000000a1'::uuid,
          'a shift inserted for someone else is forced to the employee');

select is((select count(*) from audit_log)::int, 0, 'an employee cannot read audit_log');
select is((select count(*) from accepted_conflicts)::int, 0, 'an employee cannot read accepted_conflicts');

update settings set min_time = '00:00';
select is((select min_time from settings), '05:00'::time, 'an employee cannot change settings');
update positions set name = 'Hacked' where id = 9001;
select is((select name from positions where id = 9001), 'T Cashier', 'an employee cannot change positions');
update profiles set role = 'admin' where id = auth.uid();
select is((select role from profiles where id = auth.uid()), 'employee'::user_role,
          'an employee cannot write their profile directly');

select lives_ok($$select set_language('en')$$, 'set_language is allowed');
select is((select language from profiles where id = auth.uid()), 'en', 'set_language changed the language');

select is((select count(*) from assignments where employee_id <> auth.uid())::int, 0,
          'an employee cannot see other employees'' assignments');
select throws_ok(
  $$insert into assignments (employee_id, work_date, position_id, planned_start, planned_end)
    values (auth.uid(), (now() at time zone 'America/Toronto')::date + 6, 9001, '09:00', '12:00')$$,
  '42501', null, 'an employee cannot write an assignment');
select throws_ok(
  $$insert into shift_templates (name, position_id, start_time, end_time) values ('T x', 9001, '09:00', '12:00')$$,
  '42501', null, 'an employee cannot write a shift template');
select throws_ok($$select approve_shifts(array[9101::bigint])$$, 'P0001', 'ACCESS_DENIED',
                 'an employee cannot call an admin RPC');

-- --- as admin ---------------------------------------------------------------
set local request.jwt.claims to '{"sub":"00000000-0000-4000-a000-0000000000a0","role":"authenticated"}';
select is((select count(*) from shifts where id in (9101, 9102))::int, 2, 'the admin sees every shift');
select ok((select count(*) from audit_log) > 0, 'the admin reads audit_log');

-- --- as anon (not signed in) ------------------------------------------------
reset role;
set local request.jwt.claims to '';
set local role anon;
select is((select count(*) from shifts)::int, 0, 'anon sees no shift');
select throws_ok($$select clock_in()$$, '42501', null, 'anon cannot call clock_in');
select is(ping(), 'pong', 'anon can call ping');
reset role;

-- --- function rights --------------------------------------------------------
select ok(not exists (select 1 from pg_proc where proname = 'set_config' and pronamespace = 'public'::regnamespace),
          'set_config is not exposed by the API (not in public)');
select ok(not has_function_privilege('authenticated', 'check_last_admin(uuid, user_role, boolean)', 'execute')
          and not has_function_privilege('authenticated', 'nightly_close()', 'execute')
          and not has_function_privilege('anon', 'lock_period(bigint, boolean)', 'execute'),
          'internal and admin-only functions are closed to client roles');

select * from finish();
rollback;
