-- Ejecutar UNA vez en Supabase > SQL Editor (después de 05). Se puede repetir sin dañar nada.

-- 1) Cuentas: ID propio (por ejemplo S010 o N217X) en lugar del calculado a partir del correo.
alter table cuentas add column if not exists codigo text;
create unique index if not exists cuentas_user_codigo on cuentas (user_id, codigo);

-- 2) Medios de pago: se crea la tabla si no existía y se añaden los datos de cada cuenta o tarjeta.
create table if not exists medios_pago (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id() references auth.users on delete cascade,
  created_at timestamptz default now(),
  nombre text not null, detalle text
);
alter table medios_pago
  add column if not exists abreviatura text,
  add column if not exists vence text,                -- vencimiento MM/AA
  add column if not exists codigo text,               -- código de seguridad
  add column if not exists estado text not null default 'activo' check (estado in ('activo','inactivo')),
  add column if not exists banco text,
  add column if not exists tipo text not null default 'Otro' check (tipo in ('Crédito','Débito','Otro')),
  add column if not exists descripcion text,
  add column if not exists titular text,
  add column if not exists numero text;               -- número de tarjeta (solo crédito o débito)
alter table gastos add column if not exists medio_pago_id uuid references medios_pago on delete set null;

-- Permisos de medios_pago, solo si la tabla aún no tenía ninguno (mismos que el resto de tablas en 05).
alter table medios_pago enable row level security;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'medios_pago') then
    create policy "ver datos de mi cuenta" on medios_pago for select using (user_id = cuenta_id());
    create policy "crear si no soy lector" on medios_pago for insert with check (user_id = cuenta_id() and mi_rol() <> 'lector');
    create policy "editar si no soy lector" on medios_pago for update using (user_id = cuenta_id() and mi_rol() <> 'lector') with check (user_id = cuenta_id() and mi_rol() <> 'lector');
    create policy "eliminar si no soy lector" on medios_pago for delete using (user_id = cuenta_id() and mi_rol() <> 'lector');
  end if;
end $$;

-- 3) Cuentas de recaudo: donde pagan los clientes (campo "Cuenta de recaudo" en Ingresos).
create table if not exists cuentas_recaudo (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id() references auth.users on delete cascade,
  created_at timestamptz default now(),
  nombre text not null, detalle text,
  unique (user_id, nombre)
);
alter table pagos add column if not exists cuenta_recaudo_id uuid references cuentas_recaudo on delete set null;
alter table cuentas_recaudo enable row level security;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'cuentas_recaudo') then
    create policy "ver datos de mi cuenta" on cuentas_recaudo for select using (user_id = cuenta_id());
    create policy "crear si no soy lector" on cuentas_recaudo for insert with check (user_id = cuenta_id() and mi_rol() <> 'lector');
    create policy "editar si no soy lector" on cuentas_recaudo for update using (user_id = cuenta_id() and mi_rol() <> 'lector') with check (user_id = cuenta_id() and mi_rol() <> 'lector');
    create policy "eliminar si no soy lector" on cuentas_recaudo for delete using (user_id = cuenta_id() and mi_rol() <> 'lector');
  end if;
end $$;
-- Cuentas iniciales para cada dueño de datos (quien no es invitado de otro equipo). Luego se editan en Configuración.
insert into cuentas_recaudo (user_id, nombre, created_at)
select u.id, n.nombre, now() - make_interval(secs => n.orden)
from auth.users u
cross join (values (1,'Nequi'),(2,'Bancolombia'),(3,'Daviplata'),(4,'Mercado Pago'),(5,'BBVA'),(6,'Nu')) as n(orden, nombre)
where not exists (select 1 from equipo e where e.user_id = u.id and e.aceptado)
on conflict (user_id, nombre) do nothing;

-- 4) Gastos: el concepto ya no se pide al registrar, así que deja de ser obligatorio.
alter table gastos alter column concepto drop not null;

-- 5) Gastos: consecutivo (N.º) que se asigna solo a cada gasto, incluidos los que ya existían.
alter table gastos add column if not exists num integer generated always as identity;

-- 6) Gastos: cada campo se guarda al editarlo (borrador) y el gasto queda registrado al marcar su casilla.
alter table gastos alter column monto drop not null;
alter table gastos alter column inicio drop not null;
alter table gastos add column if not exists registrado boolean not null default true;   -- los gastos que ya existían quedan registrados

-- 7) Cuentas: marca "No renovar" (esas cuentas no aparecen en las cuentas por pagar ni generan alertas).
alter table cuentas add column if not exists no_renovar boolean not null default false;
