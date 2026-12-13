-- Ejecutar UNA vez en Supabase > SQL Editor (después de 02 y 03).
create table empleados (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  nombre text not null,
  valor_hora numeric(14,2) not null default 8400 check (valor_hora >= 0),
  estado text not null default 'activo' check (estado in ('activo','inactivo'))
);
create table horas_trabajadas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  created_at timestamptz default now(),
  empleado_id uuid not null references empleados on delete cascade,
  fecha date not null,
  horas numeric(5,2) not null check (horas >= 0 and horas <= 24),
  unique (empleado_id, fecha)
);
do $$ declare t text; begin
  foreach t in array array['empleados','horas_trabajadas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy "solo mis datos" on %I for all using (user_id = auth.uid()) with check (user_id = auth.uid())', t);
  end loop;
end $$;

-- Los empleados se agregan desde la app (Horas trabajadas).
