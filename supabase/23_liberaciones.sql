-- Historial de cupos liberados (módulo Utilidades → Liberar cupo)
-- Guarda quién lo hizo, cuándo, y una copia de cómo estaba todo antes, para poder deshacerlo.
create table if not exists public.liberaciones (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz not null default now(),
  fecha date not null default current_date,
  suscripcion_id uuid references public.suscripciones(id) on delete set null,
  cliente_id uuid references public.clientes(id) on delete set null,
  cuenta_id uuid references public.cuentas(id) on delete set null,
  cancelacion_id uuid references public.cancelaciones(id) on delete set null,
  disponible_id uuid references public.suscripciones(id) on delete set null,
  id_perfil text,
  clave_cambiada boolean not null default false,
  por text,
  antes jsonb,
  deshecha boolean not null default false
);
create index if not exists liberaciones_carga on public.liberaciones (user_id, created_at desc, id);
alter table public.liberaciones enable row level security;
drop policy if exists "ver datos de mi cuenta" on public.liberaciones;
create policy "ver datos de mi cuenta" on public.liberaciones for select using (user_id = (select cuenta_id()));
drop policy if exists "crear si no soy lector" on public.liberaciones;
create policy "crear si no soy lector" on public.liberaciones for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "editar si no soy lector" on public.liberaciones;
create policy "editar si no soy lector" on public.liberaciones for update using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "eliminar si no soy lector" on public.liberaciones;
create policy "eliminar si no soy lector" on public.liberaciones for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
