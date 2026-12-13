-- 10 · Revisión opcional en cuentas
-- Ejecutar UNA vez en Supabase > SQL Editor, después del 09.
-- La revisión ya no se llena sola con "pendiente": queda vacía hasta que alguien la elija.
alter table cuentas alter column revision drop default;
-- Las cuentas importadas quedaron en "pendiente" sin que el archivo lo dijera; se dejan vacías.
update cuentas set revision = null where revision = 'pendiente';
