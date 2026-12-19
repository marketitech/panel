-- Datos que pide Nueva suscripción, por plan (Configuración → Suscripciones): 'no' (no pedir: queda vacío), 'opcional' u 'obligatorio'
alter table public.planes add column if not exists campo_nombre text check (campo_nombre in ('no','opcional','obligatorio'));
alter table public.planes add column if not exists campo_clave text check (campo_clave in ('no','opcional','obligatorio'));
-- Valores iniciales: YouTube pide nombre y clave; Spotify nada; Netflix solo el nombre (Oro nada). Vacío = nombre obligatorio, clave no.
update public.planes pl set campo_nombre='obligatorio', campo_clave='obligatorio' from public.plataformas p where p.id=pl.plataforma_id and lower(p.nombre)='youtube';
update public.planes pl set campo_nombre='no', campo_clave='no' from public.plataformas p where p.id=pl.plataforma_id and lower(p.nombre)='spotify';
update public.planes pl set campo_nombre=case when lower(trim(pl.nombre))='oro' then 'no' else 'obligatorio' end, campo_clave='no' from public.plataformas p where p.id=pl.plataforma_id and lower(p.nombre)='netflix';
