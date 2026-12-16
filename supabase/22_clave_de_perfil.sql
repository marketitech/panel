-- Clave del perfil (PIN o contraseña del perfil) en cada suscripción. "-" = el perfil no tiene clave (No aplica).
alter table public.suscripciones add column if not exists perfil_clave text;
