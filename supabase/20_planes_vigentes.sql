-- Versiones de plan vigentes: las no vigentes no se ofrecen en Cotizar ni en Nueva suscripción; en Ingresos se muestra un aviso informativo.
alter table public.planes add column if not exists vigente boolean not null default true;
