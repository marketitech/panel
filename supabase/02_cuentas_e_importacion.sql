-- Ejecutar UNA vez en Supabase > SQL Editor (para el proyecto que ya tiene schema.sql).
alter table clientes
  add column if not exists documento text,
  add column if not exists whatsapp text,
  add column if not exists email2 text,
  add column if not exists fecha_registro date;
update clientes set whatsapp = telefono where whatsapp is null;
alter table clientes add constraint clientes_user_documento unique (user_id, documento);

create table cuentas (
  id uuid primary key default gen_random_uuid(),
  num integer generated always as identity,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  plan text not null, email text not null, clave text, clave_cambio date, detalles text,
  revision text default 'pendiente' check (revision in ('pendiente','revisada','con problema')),
  fecha_creacion date default current_date,
  cupos integer not null default 5 check (cupos >= 0),
  renovacion date, instr text, forma_pago text
);
alter table cuentas enable row level security;
create policy "solo mis datos" on cuentas for all using (user_id = auth.uid()) with check (user_id = auth.uid());

alter table suscripciones add column if not exists cuenta_id uuid references cuentas on delete set null;
alter table suscripciones drop constraint if exists suscripciones_estado_check;
alter table suscripciones add constraint suscripciones_estado_check
  check (estado in ('activa','por cancelar','gratis','pausada','cancelada'));
