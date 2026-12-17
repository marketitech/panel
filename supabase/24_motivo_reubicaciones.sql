-- Motivo de cada reubicación (Utilidades → Reubicar suscripción)
alter table public.reubicaciones add column if not exists motivo text;
