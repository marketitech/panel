-- 09 · Plataforma en cada cuenta, plan opcional, estado "No aplica" y cuentas de correo
-- Ejecutar UNA vez en Supabase > SQL Editor, después del 08. Se puede volver a ejecutar sin dañar nada.

-- Plataformas: letra del ID (para importar) y tipo (streaming o correo; las de correo se ven en la pestaña Correos)
alter table plataformas
  add column if not exists prefijo text,
  add column if not exists tipo text not null default 'streaming' check (tipo in ('streaming','correo'));

-- Cuentas: la plataforma se guarda en la cuenta; el plan puede quedar vacío
alter table cuentas add column if not exists plataforma_id uuid references plataformas on delete restrict;
update cuentas c set plataforma_id = p.plataforma_id from planes p where p.id = c.plan_id and c.plataforma_id is null;
alter table cuentas alter column plan_id drop not null;

-- Estado de la cuenta: activa, inactiva o no aplica
alter table cuentas drop constraint if exists cuentas_estado_check;
alter table cuentas add constraint cuentas_estado_check check (estado in ('activa','inactiva','no aplica'));

-- Plataformas iniciales con su letra (cada dueño de datos; las que ya existan con el mismo nombre no se repiten)
insert into plataformas (user_id, nombre, prefijo, tipo)
select u.id, v.nombre, v.prefijo, v.tipo from auth.users u
cross join (values ('Paramount','A','streaming'),('Crunchyroll','C','streaming'),('Disney+','D','streaming'),('Gmail','G','correo'),
  ('Max','H','streaming'),('Netflix','N','streaming'),('Prime Video','P','streaming'),('Spotify','S','streaming'),
  ('Universal','U','streaming'),('Vix','V','streaming'),('YouTube','Y','streaming')) as v(nombre,prefijo,tipo)
where not exists (select 1 from equipo e where e.user_id = u.id and e.aceptado)
  and not exists (select 1 from plataformas p where p.user_id = u.id and lower(p.nombre) = lower(v.nombre));
