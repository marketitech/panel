-- 45 · Ofertas: condiciones que se combinan, para qué es la oferta y en qué pago se usa el cupón.
-- objetivo: retener, vender, cambiar, premiar, volver o lead (solo llena el formulario; null = sin elegir).
-- condiciones: {base: todos|cliente|ex|lead, cancelar, pago: dia|mora, dias, tiempo: nuevo|viejo, tiempo_n, subs}. Null = oferta anterior: la app usa condicion y parametro.
-- uso: null = oferta anterior (cualquier pago). La condición de plataforma sigue en plataforma_regla y plataformas.
alter table public.ofertas add column if not exists objetivo text;
alter table public.ofertas add column if not exists condiciones jsonb;
alter table public.ofertas add column if not exists uso text check (uso in ('todo','renovar','nueva','cambio'));
