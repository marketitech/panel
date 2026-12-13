-- 11 · Revisión de cuentas como texto libre
-- Ejecutar UNA vez en Supabase > SQL Editor, después del 10.
-- La columna Revisión acepta cualquier texto (por ejemplo "Correo bloqueado.").
alter table cuentas drop constraint if exists cuentas_revision_check;
-- Devuelve a Revisión los textos que una importación anterior había guardado en Detalles como "Revisión: …"
update cuentas set
  revision = substring(detalles from 'Revisión: (.*)$'),
  detalles = nullif(regexp_replace(detalles, '( · )?Revisión: .*$', ''), '')
where detalles like '%Revisión: %';
