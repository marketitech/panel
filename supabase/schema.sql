-- Caja: esquema para Supabase. Pégalo en SQL Editor y ejecútalo una vez.
create table clientes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  nombre text not null, email text, telefono text,
  estado text default 'activo' check (estado in ('activo','inactivo'))
);
create table suscripciones (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  cliente_id uuid not null references clientes on delete cascade,
  plan text not null, monto numeric(14,2) not null check (monto >= 0),
  periodicidad text default 'mensual' check (periodicidad in ('mensual','trimestral','anual')),
  proximo_cobro date,
  estado text default 'activa' check (estado in ('activa','pausada','cancelada'))
);
create table pagos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  cliente_id uuid references clientes on delete set null,
  suscripcion_id uuid references suscripciones on delete set null,
  monto numeric(14,2) not null check (monto >= 0), fecha date not null default current_date,
  metodo text default 'transferencia', nota text
);
create table gastos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  concepto text not null, categoria text,
  monto numeric(14,2) not null check (monto >= 0), fecha date not null default current_date
);
create table deudas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  tipo text not null default 'por cobrar' check (tipo in ('por cobrar','por pagar')),
  contraparte text not null, monto numeric(14,2) not null check (monto >= 0),
  abonado numeric(14,2) not null default 0 check (abonado >= 0), vencimiento date,
  estado text default 'pendiente' check (estado in ('pendiente','pagada'))
);
create table retiros (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  monto numeric(14,2) not null check (monto >= 0), fecha date not null default current_date,
  destino text, nota text
);

-- Seguridad: cada cuenta solo ve y modifica sus propios datos.
do $$ declare t text; begin
  foreach t in array array['clientes','suscripciones','pagos','gastos','deudas','retiros'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy "solo mis datos" on %I for all using (user_id = auth.uid()) with check (user_id = auth.uid())', t);
  end loop;
end $$;
