-- Módulo Ofertas: ofertas, tipos de beneficio propios y cupones de un solo uso por cliente (se redimen en Ingresos)
create table if not exists public.oferta_tipos(
 id uuid primary key default gen_random_uuid(), user_id uuid not null default cuenta_id(), created_at timestamptz default now(),
 nombre text not null, calculo text not null default 'regalo' check (calculo in ('descuento en pesos','porcentaje','días gratis','regalo')));
create table if not exists public.ofertas(
 id uuid primary key default gen_random_uuid(), user_id uuid not null default cuenta_id(), created_at timestamptz default now(),
 num bigint generated always as identity, nombre text not null, condicion text not null default 'todos', parametro integer,
 beneficio_tipo text not null default 'valor' check (beneficio_tipo in ('valor','porcentaje','dias','regalo')),
 beneficio numeric not null default 0 check (beneficio >= 0), tipo_id uuid references public.oferta_tipos(id) on delete restrict, detalle text,
 cupon text not null, mensaje text, desde date, hasta date, usos_por_cliente integer default 1, cupo integer,
 estado text not null default 'activa' check (estado in ('activa','inactiva')));
create unique index if not exists ofertas_cupon_unico on public.ofertas (user_id, upper(cupon));
create table if not exists public.cupones(
 id uuid primary key default gen_random_uuid(), user_id uuid not null default cuenta_id(), created_at timestamptz default now(),
 num bigint generated always as identity, oferta_id uuid not null references public.ofertas(id) on delete cascade,
 cliente_id uuid not null references public.clientes(id) on delete cascade, codigo text not null,
 estado text not null default 'disponible' check (estado in ('disponible','redimido','anulado')),
 pago_id uuid references public.pagos(id) on delete set null, redimido_en date);
create unique index if not exists cupones_codigo_unico on public.cupones (user_id, upper(codigo));
alter table public.pagos add column if not exists oferta_id uuid references public.ofertas(id) on delete set null;
alter table public.pagos add column if not exists cupon_id uuid references public.cupones(id) on delete set null;
alter table public.pagos add column if not exists descuento integer default 0;
do $$ declare t text; begin foreach t in array array['oferta_tipos','ofertas','cupones'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('drop policy if exists "ver datos de mi cuenta" on public.%I',t);
 execute format('create policy "ver datos de mi cuenta" on public.%I for select using (user_id = (select cuenta_id()))',t);
 execute format('drop policy if exists "crear si no soy lector" on public.%I',t);
 execute format('create policy "crear si no soy lector" on public.%I for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')',t);
 execute format('drop policy if exists "editar si no soy lector" on public.%I',t);
 execute format('create policy "editar si no soy lector" on public.%I for update using (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'') with check (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')',t);
 execute format('drop policy if exists "eliminar si no soy lector" on public.%I',t);
 execute format('create policy "eliminar si no soy lector" on public.%I for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')',t);
end loop; end $$;
-- Si se borra el ingreso donde se usó un cupón, el cupón vuelve a quedar sin usar
create or replace function public.cupon_libera_al_borrar_pago() returns trigger language plpgsql security definer set search_path=public as $$
begin update public.cupones set estado='disponible', pago_id=null, redimido_en=null where pago_id=old.id and estado='redimido'; return old; end $$;
drop trigger if exists cupon_libera on public.pagos;
create trigger cupon_libera before delete on public.pagos for each row execute function public.cupon_libera_al_borrar_pago();
-- Datos en vivo (si ya están en la publicación, ignora el error)
alter publication supabase_realtime add table public.oferta_tipos, public.ofertas, public.cupones;
