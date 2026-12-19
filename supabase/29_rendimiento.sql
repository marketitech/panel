-- 29 · Módulo Rendimiento: quién hizo cada acción.
-- Cada fila nueva de ingresos, gastos, suscripciones, cancelaciones, deudas y reubicaciones guarda sola el correo
-- de quien la creó (columna "por"). Las filas que ya existían quedan sin asesor.
do $$ declare t text; begin
  foreach t in array array['pagos','gastos','suscripciones','cancelaciones','deudas','reubicaciones'] loop
    execute format('alter table public.%I add column if not exists por text', t);
    execute format('alter table public.%I alter column por set default (auth.jwt() ->> ''email'')', t);
  end loop;
end $$;
alter table public.liberaciones alter column por set default (auth.jwt() ->> 'email');

-- Registro de acciones que no dejan una fila propia: cobros marcados (Cobros) y cambios de contraseña hechos en Cuentas.
create table if not exists public.registro (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz not null default now(),
  por text default (auth.jwt() ->> 'email'),
  tipo text not null check (tipo in ('cobro','clave')),
  ref text
);
create index if not exists registro_carga on public.registro (user_id, created_at desc);
create index if not exists registro_ref on public.registro (user_id, tipo, ref);
alter table public.registro enable row level security;
drop policy if exists "ver datos de mi cuenta" on public.registro;
create policy "ver datos de mi cuenta" on public.registro for select using (user_id = (select cuenta_id()));
drop policy if exists "crear si no soy lector" on public.registro;
create policy "crear si no soy lector" on public.registro for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "eliminar si no soy lector" on public.registro;
create policy "eliminar si no soy lector" on public.registro for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
