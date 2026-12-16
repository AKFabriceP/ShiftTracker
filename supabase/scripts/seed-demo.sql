-- T1.10 - Demo data for local development. Run by seed-accounts.ts, which
-- replaces the {{admin}}, {{alice}}, {{bob}} and {{chloe}} placeholders with
-- the ids of the Auth users it has just created. LOCAL ONLY.
--
-- Dates are relative to today (local time), so the data always looks fresh.
-- What it shows:
--   - one week of assignments (day -3 to day +3) from the 3 templates
--   - a "position" conflict (Alice and Bob on Caisse, day -1)
--   - an "employee" conflict (Chloe, two overlapping shifts, day -2)
--   - an open shift from a past day (Bob, day -2)
--   - an "End not clocked" shift (Alice, day -3, auto_closed)
--   - an absence (Chloe, day -1)
--   - an unscheduled shift (Bob, day -1)
--   - an out-of-range shift (Alice, day -2, clocked in at 04:40)
--   - a locked period with approved shifts, and the current open period
--
-- `supabase db query` runs a single statement: everything is one DO block
-- (one statement, one transaction).

do $seed$
begin

create temporary table demo_users (key text primary key, id uuid) on commit drop;
insert into demo_users values
  ('admin', '{{admin}}'), ('alice', '{{alice}}'), ('bob', '{{bob}}'), ('chloe', '{{chloe}}');

-- local date n days from today, and a local time on that day
create function pg_temp.d(n int) returns date language sql stable as $f$
  select (now() at time zone (select timezone from settings where id = 1))::date + n $f$;
create function pg_temp.ts(n int, t time) returns timestamptz language sql stable as $f$
  select (pg_temp.d(n) + t) at time zone (select timezone from settings where id = 1) $f$;
create function pg_temp.uid(k text) returns uuid language sql stable as $f$
  select id from demo_users where key = k $f$;
create function pg_temp.pos(n text) returns bigint language sql stable as $f$
  select id from positions where name = n $f$;

-- --- profiles: the 3 login identifiers are covered (number, email, phone) ---
insert into profiles (id, employee_number, first_name, last_name, email, phone, role,
                      default_position_id, language)
values
  (pg_temp.uid('admin'), 'A001', 'Admin',  'Test',     'admin@shifttracker.test', null,         'admin',    null,                    'fr'),
  (pg_temp.uid('alice'), 'E001', 'Alice',  'Tremblay', null,                      '5145550001', 'employee', pg_temp.pos('Caisse'),   'fr'),
  (pg_temp.uid('bob'),   'E002', 'Bob',    'Gagnon',   'bob@shifttracker.test',   null,         'employee', pg_temp.pos('Plancher'), 'en'),
  (pg_temp.uid('chloe'), 'E003', 'Chloé',  'Roy',      null,                      null,         'employee', pg_temp.pos('Entrepôt'), 'fr');

-- --- periods: a locked one (days -21 to -8) and the current one (-7 to +6) ---
insert into periods (start_date, end_date) values (pg_temp.d(-21), pg_temp.d(-8)),
                                                  (pg_temp.d(-7),  pg_temp.d(6));

-- --- one week of assignments (Bob has none on day -1: he works unscheduled) ---
insert into assignments (employee_id, work_date, template_id)
select pg_temp.uid(e.key), pg_temp.d(n), t.id
  from (values ('alice', 'Matin'), ('bob', 'Soir'), ('chloe', 'Entrepôt jour')) as e(key, template)
  join shift_templates t on t.name = e.template
  cross join generate_series(-3, 3) as n
 where not (e.key = 'bob' and n = -1);

-- --- shifts. Context 'clock': live clock-ins are allowed outside the range ---
perform set_config('app.context', 'clock', true);

insert into shifts (employee_id, position_id, starts_at, ends_at, source, auto_closed) values
  -- Alice: day -3 end not clocked (closed by the nightly close), day -2 out of range, day -1 normal
  (pg_temp.uid('alice'), pg_temp.pos('Caisse'),   pg_temp.ts(-3, '05:58'), pg_temp.ts(-3, '14:00'), 'clock',  true),
  (pg_temp.uid('alice'), pg_temp.pos('Caisse'),   pg_temp.ts(-2, '04:40'), pg_temp.ts(-2, '13:55'), 'clock',  false),
  (pg_temp.uid('alice'), pg_temp.pos('Caisse'),   pg_temp.ts(-1, '06:02'), pg_temp.ts(-1, '14:01'), 'clock',  false),
  -- Bob: day -3 normal, day -1 unscheduled on Caisse (overlaps Alice: position conflict)
  (pg_temp.uid('bob'),   pg_temp.pos('Plancher'), pg_temp.ts(-3, '13:57'), pg_temp.ts(-3, '22:05'), 'clock',  false),
  (pg_temp.uid('bob'),   pg_temp.pos('Caisse'),   pg_temp.ts(-1, '10:00'), pg_temp.ts(-1, '15:00'), 'manual', false),
  -- Chloe: day -3 normal, day -2 two overlapping shifts (employee conflict); day -1 absent
  (pg_temp.uid('chloe'), pg_temp.pos('Entrepôt'), pg_temp.ts(-3, '08:00'), pg_temp.ts(-3, '16:00'), 'clock',  false),
  (pg_temp.uid('chloe'), pg_temp.pos('Entrepôt'), pg_temp.ts(-2, '08:00'), pg_temp.ts(-2, '12:00'), 'clock',  false),
  (pg_temp.uid('chloe'), pg_temp.pos('Entrepôt'), pg_temp.ts(-2, '11:00'), pg_temp.ts(-2, '16:00'), 'manual', false);

-- Bob: open shift from day -2 (inserted last: an open shift reaches infinity)
insert into shifts (employee_id, position_id, starts_at, source)
values (pg_temp.uid('bob'), pg_temp.pos('Plancher'), pg_temp.ts(-2, '14:00'), 'clock');

-- locked period: two approved shifts on day -10, then lock
insert into shifts (employee_id, position_id, starts_at, ends_at, source, status) values
  (pg_temp.uid('alice'), pg_temp.pos('Caisse'),   pg_temp.ts(-10, '06:00'), pg_temp.ts(-10, '14:00'), 'clock', 'approved'),
  (pg_temp.uid('chloe'), pg_temp.pos('Entrepôt'), pg_temp.ts(-10, '08:00'), pg_temp.ts(-10, '16:00'), 'clock', 'approved');

perform set_config('app.context', '', true);

update periods set locked = true, locked_at = now(), locked_by = pg_temp.uid('admin'), frozen_rounding = 0
 where start_date = pg_temp.d(-21);

-- Alice's day -1 shift already approved by the admin
update shifts set status = 'approved'
 where employee_id = pg_temp.uid('alice') and starts_at = pg_temp.ts(-1, '06:02');

-- Chloe absent on day -1
update assignments set status = 'absent'
 where employee_id = pg_temp.uid('chloe') and work_date = pg_temp.d(-1);

-- the nightly close has run up to yesterday: tonight's close will handle Bob's
-- open shift (until then it shows as "open shift from a past day")
update settings set last_close_date = pg_temp.d(-1) where id = 1;

end $seed$;
