-- 15: vista por defecto para todo el equipo (la guarda un administrador).
-- Cada persona ve su propia vista si guardó una; si no, la del equipo; si no hay, la original.
create table if not exists public.vistas_equipo (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id() references auth.users(id) on delete cascade,
  clave text not null,
  cfg jsonb not null default '{}'::jsonb,
  actualizado timestamptz not null default now(),
  unique (user_id, clave)
);
alter table public.vistas_equipo enable row level security;
drop policy if exists "ver vistas del equipo" on public.vistas_equipo;
create policy "ver vistas del equipo" on public.vistas_equipo for select to authenticated
  using (user_id = cuenta_id());
drop policy if exists "admin gestiona vistas del equipo" on public.vistas_equipo;
create policy "admin gestiona vistas del equipo" on public.vistas_equipo for all to authenticated
  using (user_id = cuenta_id() and mi_rol() = 'admin')
  with check (user_id = cuenta_id() and mi_rol() = 'admin');
