-- 65 · Disney+: los tipos de cuenta pasan a llamarse Media, Alta, Muy alta y Excelente. Los planes de suscripción conservan su nombre.
-- plan_venta = nombre del plan de suscripción que le corresponde a un plan de cuenta cuando no se llaman igual (vacío = se llaman igual).
-- Nueva suscripción lo usa para buscar cupo en las cuentas del tipo correcto.
alter table public.planes add column if not exists plan_venta text;

update public.planes p set plan_venta = p.nombre, nombre = n.nuevo
from (values ('Aventura','Media'),('Fantasía','Alta'),('Royal','Muy alta'),('Utopía','Excelente')) n(viejo, nuevo), public.plataformas pl
where pl.id = p.plataforma_id and pl.nombre = 'Disney+' and p.tipo = 'cuenta' and p.nombre = n.viejo;
