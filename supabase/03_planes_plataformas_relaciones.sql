-- Ejecutar UNA vez en Supabase > SQL Editor (después de 02). Requiere tablas vacías por las columnas obligatorias.
create table plataformas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  nombre text not null, detalles text
);
create table planes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  plataforma_id uuid not null references plataformas on delete restrict,
  nombre text not null,
  perfiles integer not null default 1 check (perfiles >= 1),
  precio numeric(14,2) check (precio >= 0)
);
do $$ declare t text; begin
  foreach t in array array['plataformas','planes'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy "solo mis datos" on %I for all using (user_id = auth.uid()) with check (user_id = auth.uid())', t);
  end loop;
end $$;

alter table cuentas add column plan_id uuid references planes on delete restrict;
alter table cuentas alter column plan drop not null;
alter table cuentas alter column plan_id set not null;

alter table suscripciones alter column plan drop not null;
alter table suscripciones drop constraint if exists suscripciones_cuenta_id_fkey;
alter table suscripciones add constraint suscripciones_cuenta_id_fkey foreign key (cuenta_id) references cuentas on delete restrict;
alter table suscripciones alter column cuenta_id set not null;

alter table gastos
  add column cuenta_id uuid not null references cuentas on delete restrict,
  add column inicio date not null,
  add column duracion integer not null default 1 check (duracion >= 1),
  add column unidad text not null default 'meses' check (unidad in ('meses','días','semanas','años'));

alter table deudas add column cliente_id uuid not null references clientes on delete restrict;
alter table deudas alter column contraparte drop not null;
alter table retiros add column cliente_id uuid not null references clientes on delete restrict;
