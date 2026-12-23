-- 46 · Ofertas: vigencia del cupón en días desde que se solicita.
-- ofertas.vigencia_dias: días para usar cada cupón (null = sin límite propio; solo cuentan las fechas de la oferta).
-- cupones.vence: último día para usarlo. Se fija al crear el cupón; cambiar la oferta después no lo mueve. Null = no vence por días.
alter table public.ofertas add column if not exists vigencia_dias integer check (vigencia_dias >= 1);
alter table public.cupones add column if not exists vence date;
