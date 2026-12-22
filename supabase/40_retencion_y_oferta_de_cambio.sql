-- 40 · Ofertas: retención (posible cancelación) y cambio de suscripción.
-- clientes.retencion_en / retencion_por: casilla que se marca a mano en Ofertas → Por cliente (null = sin marcar).
-- ofertas.requiere_retencion: solo la reciben clientes con esa casilla marcada.
-- ofertas.es_cambio: es para cambiar una suscripción por otra; solo cambia el texto y la imagen del cupón (la anterior se cancela a mano).
alter table public.clientes add column if not exists retencion_en timestamptz;
alter table public.clientes add column if not exists retencion_por text;
alter table public.ofertas add column if not exists requiere_retencion boolean not null default false;
alter table public.ofertas add column if not exists es_cambio boolean not null default false;
