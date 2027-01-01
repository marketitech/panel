-- 58 · Lo hecho al reubicar sale ya marcado en Liberar cupo.
-- La suscripción en C que queda en la cuenta anterior guarda qué pasos ya se hicieron al reubicar.
alter table public.suscripciones
  add column if not exists reub_perfil boolean,  -- se borró el perfil anterior
  add column if not exists reub_regla boolean,   -- se quitó la regla anterior
  add column if not exists reub_clave boolean;   -- se cambió la contraseña de la cuenta anterior

-- Si la suscripción cambia de estado (se libera, se recupera o se deshace), lo marcado ya no vale: se vuelve a preguntar.
create or replace function public.reub_limpia() returns trigger language plpgsql set search_path to 'public' as $$
begin
  new.reub_perfil := null; new.reub_regla := null; new.reub_clave := null;
  return new;
end $$;
drop trigger if exists aa_reub_limpia on public.suscripciones;
create trigger aa_reub_limpia before update on public.suscripciones for each row
  when (old.estado is distinct from new.estado and (old.reub_perfil is not null or old.reub_regla is not null or old.reub_clave is not null))
  execute function public.reub_limpia();
