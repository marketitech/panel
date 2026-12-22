-- 40 · Ofertas: habilitar el cupón unos días después de creado.
-- ofertas.dias_espera: días entre que se solicita el cupón y se puede usar (null o 0: de inmediato).
-- cupones.habilitado_desde: fecha desde la que se acepta ese cupón (null: de inmediato). Se fija al crearlo; cambiar la oferta no la mueve.
alter table public.ofertas add column if not exists dias_espera integer check (dias_espera >= 0);
alter table public.cupones add column if not exists habilitado_desde date;
