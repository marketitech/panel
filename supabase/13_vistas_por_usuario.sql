-- 13: vistas de tablas (orden y ancho de columnas) guardadas por usuario
create table if not exists public.vistas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  clave text not null,
  cfg jsonb not null default '{}'::jsonb,
  actualizado timestamptz not null default now(),
  unique (user_id, clave)
);
alter table public.vistas enable row level security;
drop policy if exists "mis vistas" on public.vistas;
create policy "mis vistas" on public.vistas for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Color de cada plataforma (opcional; si está vacío la app usa el color conocido de la marca)
alter table public.plataformas add column if not exists color text;
