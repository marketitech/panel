-- 07 · Datos en vivo, borradores de deudas y usuarios que no se eliminan
-- Ejecutar UNA vez en Supabase > SQL Editor, después del 06. Se puede volver a ejecutar sin dañar nada.

-- 1) Datos en vivo: publica los cambios de las tablas para que la app los reciba sin recargar la página.
do $$ declare t text; begin
  foreach t in array array['clientes','suscripciones','pagos','gastos','deudas','retiros','cuentas','plataformas','planes',
                           'medios_pago','cuentas_recaudo','empleados','horas_trabajadas','equipo'] loop
    if to_regclass('public.' || t) is not null
       and exists (select 1 from pg_publication where pubname = 'supabase_realtime')
       and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- 2) Deudas: se guardan como borrador mientras se llenan y quedan en firme al pulsar "Registrar deuda".
alter table deudas add column if not exists registrado boolean not null default true;
alter table deudas alter column monto drop not null;

-- 3) Usuarios: no se eliminan (ni desde la app ni por la API). Se conservan con su historial.
drop policy if exists "eliminar si no soy lector" on clientes;
