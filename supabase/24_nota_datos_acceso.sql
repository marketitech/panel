-- Nota al final del mensaje de datos de acceso, por plan (Configuración → Suscripciones)
alter table public.planes add column if not exists nota_acceso text;
