-- Suscripciones borradas (módulo Utilidades → Borrar suscripción)
-- Guarda una copia completa de la fila borrada y los ingresos, deudas, cancelaciones, reubicaciones y cupos liberados
-- que estaban unidos a ella, para poder deshacer el borrado y dejarlo todo como estaba.
create table if not exists public.borrados (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz not null default now(),
  fecha date not null default current_date,
  suscripcion_id uuid,
  num bigint,
  id_perfil text,
  cliente_id uuid references public.clientes(id) on delete set null,
  cuenta_id uuid references public.cuentas(id) on delete set null,
  estado text,
  por text,
  fila jsonb not null,
  enlaces jsonb not null default '{}'::jsonb,
  restaurada boolean not null default false
);
create index if not exists borrados_carga on public.borrados (user_id, created_at desc, id);
alter table public.borrados enable row level security;
drop policy if exists "ver datos de mi cuenta" on public.borrados;
create policy "ver datos de mi cuenta" on public.borrados for select using (user_id = (select cuenta_id()));
drop policy if exists "crear si no soy lector" on public.borrados;
create policy "crear si no soy lector" on public.borrados for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "editar si no soy lector" on public.borrados;
create policy "editar si no soy lector" on public.borrados for update using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "eliminar si no soy lector" on public.borrados;
create policy "eliminar si no soy lector" on public.borrados for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');

-- Deshacer un borrado: vuelve a crear la fila con el mismo id y el mismo número S, y la une otra vez a sus registros.
-- Corre con los permisos de quien la llama (las reglas de acceso de cada tabla siguen aplicando).
create or replace function public.restaurar_suscripcion(b uuid) returns void
language plpgsql security invoker set search_path = public as $$
declare r public.borrados; sid uuid;
begin
  select * into r from public.borrados where id = b and not restaurada for update;
  if not found then raise exception 'Ese borrado no existe o ya se deshizo.'; end if;
  sid := (r.fila->>'id')::uuid;
  if exists (select 1 from public.suscripciones where id = sid) then raise exception 'La suscripción ya existe.'; end if;
  insert into public.suscripciones overriding system value
    select * from jsonb_populate_record(null::public.suscripciones, r.fila);
  update public.pagos set suscripcion_id = sid where suscripcion_id is null and id in (select (jsonb_array_elements_text(coalesce(r.enlaces->'pagos','[]')))::uuid);
  update public.deudas set suscripcion_id = sid where suscripcion_id is null and id in (select (jsonb_array_elements_text(coalesce(r.enlaces->'deudas','[]')))::uuid);
  update public.cancelaciones set suscripcion_id = sid where suscripcion_id is null and id in (select (jsonb_array_elements_text(coalesce(r.enlaces->'cancelaciones','[]')))::uuid);
  update public.reubicaciones set suscripcion_id = sid where suscripcion_id is null and id in (select (jsonb_array_elements_text(coalesce(r.enlaces->'reubicaciones','[]')))::uuid);
  update public.liberaciones set suscripcion_id = sid where suscripcion_id is null and id in (select (jsonb_array_elements_text(coalesce(r.enlaces->'liberaciones','[]')))::uuid);
  update public.liberaciones set disponible_id = sid where disponible_id is null and id in (select (jsonb_array_elements_text(coalesce(r.enlaces->'liberaciones_disp','[]')))::uuid);
  update public.borrados set restaurada = true where id = b;
end $$;
grant execute on function public.restaurar_suscripcion(uuid) to authenticated;
