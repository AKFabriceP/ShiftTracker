-- T1.1 - Schema: extensions, types, tables, indexes.
-- Business rules (triggers, RLS, RPCs) come in later migrations.

-- Needed for GiST indexes and exclusion constraints mixing a scalar
-- (bigint / uuid) with a range.
create extension if not exists btree_gist with schema extensions;

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------
create type user_role as enum ('employee', 'admin');
create type shift_status as enum ('submitted', 'approved');
create type shift_source as enum ('clock', 'manual', 'admin');
create type assignment_status as enum ('scheduled', 'clocked', 'absent');

-- ---------------------------------------------------------------------------
-- Settings (single row)
-- ---------------------------------------------------------------------------
create table settings (
  id               smallint primary key default 1 check (id = 1),
  timezone         text     not null default 'America/Toronto',
  min_time         time     not null default '05:00',
  max_time         time     not null default '23:00',
  rounding_minutes smallint not null default 0
                   check (rounding_minutes in (0, 1, 5, 6, 10, 15, 30)),
  retention_days   int      not null default 1095,    -- 3 years (record of hours)
  default_language text     not null default 'fr' check (default_language in ('fr', 'en')),
  last_close_date  date,                               -- last day handled by the nightly close
  period_length_days smallint not null default 14
                   check (period_length_days between 7 and 31),   -- D11
  period_anchor_date date                              -- first day of the first pay period; null = no generation
);

-- The application does not work without this row.
insert into settings (id) values (1) on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Positions
-- ---------------------------------------------------------------------------
create table positions (
  id     bigint generated always as identity primary key,
  name   text not null unique,
  active boolean not null default true
);

-- ---------------------------------------------------------------------------
-- Profiles (one per auth user)
-- ---------------------------------------------------------------------------
create table profiles (
  id                  uuid primary key references auth.users on delete cascade,
  employee_number     text not null unique,
  first_name          text not null,
  last_name           text not null,
  email               text unique,          -- optional login identifier
  phone               text unique,          -- digits only, normalized
  role                user_role not null default 'employee',
  default_position_id bigint references positions,
  language            text not null default 'fr' check (language in ('fr', 'en')),
  active              boolean not null default true,
  pin_failures        smallint not null default 0,
  locked_until        timestamptz
);

-- ---------------------------------------------------------------------------
-- Pay periods (no overlap: 23P01 -> PERIOD_OVERLAP)
-- ---------------------------------------------------------------------------
create table periods (
  id              bigint generated always as identity primary key,
  start_date      date not null,
  end_date        date not null check (end_date >= start_date),
  locked          boolean not null default false,
  locked_at       timestamptz,
  locked_by       uuid references profiles,
  frozen_rounding smallint,           -- rounding applied when locked
  constraint periods_overlap exclude using gist
    (daterange(start_date, end_date, '[]') with &&)
);

-- ---------------------------------------------------------------------------
-- Planned schedule (local times)
-- ---------------------------------------------------------------------------
create table shift_templates (
  id          bigint generated always as identity primary key,
  name        text   not null unique,     -- e.g. "Morning cashier"
  position_id bigint not null references positions,
  start_time  time   not null,
  end_time    time   not null check (end_time > start_time),
  active      boolean not null default true
);

create table assignments (
  id            bigint generated always as identity primary key,
  employee_id   uuid   not null references profiles,
  work_date     date   not null,
  template_id   bigint references shift_templates,   -- null = one-off assignment
  position_id   bigint not null references positions,
  planned_start time   not null,                   -- copied from the template on insert
  planned_end   time   not null check (planned_end > planned_start),
  status        assignment_status not null default 'scheduled',
  note          text,
  -- 23P01 -> ASSIGNMENT_OVERLAP (told apart from periods_overlap by name)
  constraint assignments_overlap exclude using gist
    (employee_id with =, tsrange(work_date + planned_start, work_date + planned_end) with &&)
);
create index assignments_work_date on assignments (work_date);

-- ---------------------------------------------------------------------------
-- Shifts (actual worked time)
-- ---------------------------------------------------------------------------
create table shifts (
  id            bigint generated always as identity primary key,
  employee_id   uuid   not null references profiles,
  position_id   bigint not null references positions,
  starts_at     timestamptz not null,
  ends_at       timestamptz check (ends_at > starts_at),
  status        shift_status not null default 'submitted',
  source        shift_source not null,
  note          text,
  assignment_id bigint references assignments on delete set null,  -- null = unscheduled
  auto_closed   boolean not null default false,   -- end set by the nightly close
  -- an open shift extends to infinity, so it conflicts with later shifts (on purpose).
  -- greatest(): an end before the start must reach the check above (23514 ->
  -- END_BEFORE_START); tstzrange would otherwise fail first with 22000.
  time_range    tstzrange generated always as
               (tstzrange(starts_at, greatest(coalesce(ends_at, 'infinity'), starts_at), '[)')) stored,
  created_by    uuid default auth.uid(),
  created_at    timestamptz not null default now(),
  updated_by    uuid,
  updated_at    timestamptz
);

-- only one open shift per employee (23505 -> SHIFT_ALREADY_OPEN)
create unique index shifts_one_open on shifts (employee_id) where ends_at is null;
create index shifts_position_range on shifts using gist (position_id, time_range);
create index shifts_employee_range on shifts using gist (employee_id, time_range);
create index shifts_starts_at on shifts (starts_at);
create index shifts_assignment on shifts (assignment_id);

-- ---------------------------------------------------------------------------
-- Conflicts accepted by an admin
-- ---------------------------------------------------------------------------
create table accepted_conflicts (
  shift_a    bigint references shifts on delete cascade,
  shift_b    bigint references shifts on delete cascade,
  note       text not null,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (shift_a, shift_b),
  check (shift_a < shift_b)
);

-- ---------------------------------------------------------------------------
-- Audit log (filled by triggers, T1.5)
-- ---------------------------------------------------------------------------
create table audit_log (
  id         bigint generated always as identity primary key,
  table_name text not null,
  row_id     text not null,
  action     text not null,          -- INSERT, UPDATE, DELETE
  old_data   jsonb,
  new_data   jsonb,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index audit_log_created_at on audit_log (created_at);
