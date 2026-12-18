-- Ajustes de texto de la app (por ejemplo los mensajes para el cliente de Configuración → Ingresos). Una fila por ajuste (clave).
create table if not exists public.ajustes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz not null default now(),
  clave text not null,
  valor text,
  unique (user_id, clave)
);
alter table public.ajustes enable row level security;
drop policy if exists "ver datos de mi cuenta" on public.ajustes;
create policy "ver datos de mi cuenta" on public.ajustes for select using (user_id = (select cuenta_id()));
drop policy if exists "crear si no soy lector" on public.ajustes;
create policy "crear si no soy lector" on public.ajustes for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "editar si no soy lector" on public.ajustes;
create policy "editar si no soy lector" on public.ajustes for update using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "eliminar si no soy lector" on public.ajustes;
create policy "eliminar si no soy lector" on public.ajustes for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
grant select, insert, update, delete on public.ajustes to authenticated;
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'ajustes') then
    alter publication supabase_realtime add table public.ajustes;
  end if;
end $$;
