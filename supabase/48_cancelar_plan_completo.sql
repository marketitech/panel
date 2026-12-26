-- 48 · Cancelar un plan de varios perfiles (como Cisne2) con una sola cancelación.
-- suscripcion_id sigue siendo el primer perfil; otras guarda los demás perfiles del mismo plan que se cancelan con él.
alter table public.cancelaciones add column if not exists otras uuid[] not null default '{}';
