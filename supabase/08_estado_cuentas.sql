-- 08 · Estado de las cuentas (activa o inactiva)
-- Ejecutar UNA vez en Supabase > SQL Editor, después del 07. Se puede volver a ejecutar sin dañar nada.
-- Las cuentas que ya existen quedan como "activa".
alter table cuentas add column if not exists estado text not null default 'activa' check (estado in ('activa','inactiva'));
