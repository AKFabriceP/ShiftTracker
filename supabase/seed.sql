-- T1.10 - Local seed, run by `supabase db reset` after the migrations.
-- Data without accounts only: accounts and demo shifts come from
-- supabase/scripts/seed-accounts.ts (Auth users must be created through the API).

update settings
   set timezone = 'America/Toronto',
       min_time = '05:00', max_time = '23:00',
       rounding_minutes = 0,
       retention_days = 1095,
       default_language = 'fr'
 where id = 1;

insert into positions (name) values ('Caisse'), ('Plancher'), ('Entrepôt');

insert into shift_templates (name, position_id, start_time, end_time)
select t.name, p.id, t.start_time, t.end_time
  from (values ('Matin',         'Caisse',   time '06:00', time '14:00'),
               ('Soir',          'Plancher', time '14:00', time '22:00'),
               ('Entrepôt jour', 'Entrepôt', time '08:00', time '16:00'))
       as t(name, position, start_time, end_time)
  join positions p on p.name = t.position;
