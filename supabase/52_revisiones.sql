-- 52 · Revisiones periódicas de las cuentas (Cuentas → Revisiones).
-- revision_reglas: qué se revisa, en qué plataforma y cada cuánto. revisiones: cada vez que alguien marca un resultado.
create table if not exists public.revision_reglas (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz not null default now(),
  nombre text not null,
  plataforma_id uuid not null references public.plataformas(id) on delete cascade,
  cada_meses int not null default 1 check (cada_meses between 1 and 12),
  alcance text not null default 'cuenta' check (alcance in ('cuenta','cliente')),     -- una revisión por cuenta o una por cada cliente de la cuenta
  momento text not null default 'ultima' check (momento in ('ultima','renovacion')),  -- desde la última revisión, o unos días antes de renovar la cuenta
  dias_antes int not null default 5 check (dias_antes between 0 and 28),
  instruccion text,
  resultados text[] not null default '{Hecha}' check (cardinality(resultados) > 0),
  activa boolean not null default true,
  inicio date not null default ((now() at time zone 'America/Bogota')::date)
);
create table if not exists public.revisiones (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz not null default now(),
  fecha date not null default ((now() at time zone 'America/Bogota')::date),
  regla_id uuid not null references public.revision_reglas(id) on delete cascade,
  cuenta_id uuid references public.cuentas(id) on delete set null,
  suscripcion_id uuid references public.suscripciones(id) on delete set null,
  cliente_id uuid references public.clientes(id) on delete set null,
  ref text,
  resultado text not null,
  hecha boolean not null default true,   -- false = No se pudo: sigue pendiente
  nota text,
  ciclo date,                            -- fecha en que tocaba; con ella se calcula la siguiente
  por text default (auth.jwt() ->> 'email')
);
create index if not exists revision_reglas_carga on public.revision_reglas (user_id, created_at desc, id);
create index if not exists revisiones_carga on public.revisiones (user_id, created_at desc, id);
create index if not exists revisiones_regla on public.revisiones (regla_id);
create index if not exists revisiones_cuenta on public.revisiones (cuenta_id);
create index if not exists revisiones_suscripcion on public.revisiones (suscripcion_id);
create index if not exists revisiones_cliente on public.revisiones (cliente_id);
create index if not exists revision_reglas_plataforma on public.revision_reglas (plataforma_id);
do $$ declare t text; begin
  foreach t in array array['revision_reglas','revisiones'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "ver datos de mi cuenta" on public.%I', t);
    execute format('create policy "ver datos de mi cuenta" on public.%I for select using (user_id = (select cuenta_id()))', t);
    execute format('drop policy if exists "crear si no soy lector" on public.%I', t);
    execute format('create policy "crear si no soy lector" on public.%I for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')', t);
    execute format('drop policy if exists "editar si no soy lector" on public.%I', t);
    execute format('create policy "editar si no soy lector" on public.%I for update using (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'') with check (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')', t);
    execute format('drop policy if exists "eliminar si no soy lector" on public.%I', t);
    execute format('create policy "eliminar si no soy lector" on public.%I for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')', t);
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
