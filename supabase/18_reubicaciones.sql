-- Historial de reubicaciones (módulo Utilidades → Reubicar suscripción)
create table if not exists public.reubicaciones (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz not null default now(),
  fecha date not null default current_date,
  suscripcion_id uuid references public.suscripciones(id) on delete set null,
  cliente_id uuid references public.clientes(id) on delete set null,
  cuenta_origen uuid references public.cuentas(id) on delete set null,
  perfil_origen text,
  cuenta_destino uuid references public.cuentas(id) on delete set null,
  perfil_destino text,
  id_origen text,
  id_destino text,
  clave_cambiada boolean not null default false
);
create index if not exists reubicaciones_carga on public.reubicaciones (user_id, created_at desc, id);
alter table public.reubicaciones enable row level security;
drop policy if exists "ver datos de mi cuenta" on public.reubicaciones;
create policy "ver datos de mi cuenta" on public.reubicaciones for select using (user_id = (select cuenta_id()));
drop policy if exists "crear si no soy lector" on public.reubicaciones;
create policy "crear si no soy lector" on public.reubicaciones for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "eliminar si no soy lector" on public.reubicaciones;
create policy "eliminar si no soy lector" on public.reubicaciones for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
