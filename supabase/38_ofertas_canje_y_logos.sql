-- 38 · Ofertas: cupones solo para ciertas plataformas, y logo de cada plataforma.
-- canje_plataformas: si tiene plataformas, el cupón solo se acepta en Ingresos en el pago de una suscripción de esas plataformas.
-- plataformas.logo: imagen pequeña (PNG en base64) que usa la imagen del cupón.
alter table public.ofertas add column if not exists canje_plataformas uuid[];
alter table public.plataformas add column if not exists logo text;
