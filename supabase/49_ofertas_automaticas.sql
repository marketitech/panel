-- 49 · Ofertas automáticas tras una cancelación.
-- ofertas.auto: la regla (null = la oferta se da a mano). {plataformas:[ids], motivos:[...], sin:'mismas'|'ninguna'|'', dias:7, rec:1 (meses) o null, vence:15 o null, msg_rec: texto propio del recordatorio o null}
-- La app crea el cupón cuando se cumplen los días y lo deja en Ofertas → Por compartir.
alter table public.ofertas add column if not exists auto jsonb;
-- La cancelación que dio origen al cupón, cuándo toca el recordatorio y cuándo se compartió cada uno
alter table public.cupones add column if not exists cancelacion_id uuid references public.cancelaciones(id) on delete set null;
alter table public.cupones add column if not exists recordar_el date;
alter table public.cupones add column if not exists compartido_en timestamptz;
alter table public.cupones add column if not exists compartido_por text;
alter table public.cupones add column if not exists recordado_en timestamptz;
-- Un solo cupón por oferta y cancelación, aunque varias personas tengan la app abierta
create unique index if not exists cupones_auto_unico on public.cupones (oferta_id, cancelacion_id) where cancelacion_id is not null;
-- No enviar: esta cancelación no genera cupones automáticos
alter table public.cancelaciones add column if not exists sin_oferta boolean not null default false;
