-- 37 · Ofertas: condición de plataforma.
-- Además de su condición, una oferta puede pedir que el cliente tenga (o que no tenga) una suscripción a ciertas plataformas.
-- plataforma_regla: null (sin requisito), 'tiene' o 'no tiene'. plataformas: las plataformas elegidas.
alter table public.ofertas add column if not exists plataforma_regla text check (plataforma_regla in ('tiene','no tiene'));
alter table public.ofertas add column if not exists plataformas uuid[];
