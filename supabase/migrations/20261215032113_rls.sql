-- T1.3 - Row level security: is_admin(), RLS on every table, policies,
-- and execute rights on functions closed by default.

-- ---------------------------------------------------------------------------
-- is_admin(): security definer, otherwise the profiles policy would trigger
-- the profiles RLS inside itself (recursion).
-- ---------------------------------------------------------------------------
create function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles
                 where id = auth.uid() and role = 'admin' and active);
$$;

-- ---------------------------------------------------------------------------
-- Enable RLS on the 9 tables (no policy = no access)
-- ---------------------------------------------------------------------------
alter table settings           enable row level security;
alter table positions          enable row level security;
alter table profiles           enable row level security;
alter table periods            enable row level security;
alter table shifts             enable row level security;
alter table accepted_conflicts enable row level security;
alter table audit_log          enable row level security;
alter table shift_templates    enable row level security;
alter table assignments        enable row level security;

-- settings / positions / periods: readable by any signed-in user
create policy read on settings for select to authenticated using (true);
create policy admin_write on settings for update to authenticated
  using (is_admin()) with check (is_admin());
create policy read on positions for select to authenticated using (true);
create policy admin_write on positions for all to authenticated
  using (is_admin()) with check (is_admin());
create policy read on periods for select to authenticated using (true);
create policy admin_write on periods for insert to authenticated
  with check (is_admin());          -- locking goes through the RPCs

-- profiles: self or admin, no writes from the client (RPCs only)
create policy read on profiles for select to authenticated
  using (id = auth.uid() or is_admin());

-- shifts: own shifts or admin (the shifts_rules trigger adds the business rules)
create policy read on shifts for select to authenticated
  using (employee_id = auth.uid() or is_admin());
create policy insert_own on shifts for insert to authenticated
  with check (employee_id = auth.uid() or is_admin());
create policy update_own on shifts for update to authenticated
  using (employee_id = auth.uid() or is_admin())
  with check (employee_id = auth.uid() or is_admin());
create policy delete_own on shifts for delete to authenticated
  using (employee_id = auth.uid() or is_admin());

-- accepted_conflicts and audit_log: admin only
create policy admin on accepted_conflicts for all to authenticated
  using (is_admin()) with check (is_admin());
create policy admin_read on audit_log for select to authenticated
  using (is_admin());

-- schedule: templates readable by all, assignments by the employee concerned; admin writes
create policy read on shift_templates for select to authenticated using (true);
create policy admin_write on shift_templates for all to authenticated
  using (is_admin()) with check (is_admin());
create policy read on assignments for select to authenticated
  using (employee_id = auth.uid() or is_admin());
create policy admin_write on assignments for all to authenticated
  using (is_admin()) with check (is_admin());

-- ---------------------------------------------------------------------------
-- Function execute rights: closed by default, opened explicitly
-- ---------------------------------------------------------------------------
-- PostgreSQL grants execute on every new function to PUBLIC (so to anon) by a
-- *global* default that a schema-level revoke cannot remove: hence the first
-- "alter default privileges" without "in schema". Supabase also grants execute
-- to anon and authenticated in public: removed too. Each function is then
-- opened explicitly with "grant execute ... to authenticated" (or anon).
revoke execute on all functions in schema public from public, anon, authenticated;
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon, authenticated;

-- the policies call is_admin() with the caller's rights
grant execute on function is_admin() to authenticated;
