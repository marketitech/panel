-- 63 · Módulo Incidencias: cédula → suscripción → problema → solución → solucionada.
-- incidencia_problemas: qué puede fallar en cada plataforma y cómo se resuelve (Configuración → Incidencias). plataforma_id vacío = suscripciones Canceladas.
-- incidencia_imagenes: la imagen que se subió para un problema; va aparte y se trae solo al abrirlo. incidencias: cada caso atendido.
create table public.incidencia_problemas(
  id uuid primary key default gen_random_uuid(), user_id uuid not null default cuenta_id(), created_at timestamptz not null default now(),
  plataforma_id uuid references public.plataformas(id) on delete cascade,
  titulo text not null check (trim(titulo) <> '' and length(titulo) <= 120),
  pasos text not null default '' check (length(pasos) <= 1000),        -- qué hace el equipo, uno por línea
  mensaje text not null default '' check (length(mensaje) <= 3000),    -- con {nombre}, {plataforma}, {perfil} y {datos} (el mismo mensaje de Datos de acceso de Suscripciones)
  reubicar boolean not null default false,                             -- muestra el botón Reubicar
  tv text[],                                                           -- imagen dibujada por la app: opciones del aviso en la TV; la última es la correcta
  imagen_en timestamptz,                                               -- cuándo se subió una imagen propia (vacío = no hay)
  orden int not null default 0);
create table public.incidencia_imagenes(
  problema_id uuid primary key references public.incidencia_problemas(id) on delete cascade, user_id uuid not null default cuenta_id(),
  imagen text not null check (imagen like 'data:image/%' and length(imagen) <= 1500000));
create table public.incidencias(
  id uuid primary key default gen_random_uuid(), user_id uuid not null default cuenta_id(), created_at timestamptz not null default now(),
  cliente_id uuid references public.clientes(id) on delete cascade,
  suscripcion_id uuid references public.suscripciones(id) on delete set null,
  cuenta_id uuid references public.cuentas(id) on delete set null,
  problema_id uuid references public.incidencia_problemas(id) on delete set null,
  ref text, problema text not null,                                    -- ID del perfil y nombre del problema en ese momento
  estado text not null default 'pendiente' check (estado in ('pendiente','solucionada')),
  por text default (auth.jwt() ->> 'email'), resuelta_en timestamptz, resuelta_por text);
create index incidencia_problemas_carga on public.incidencia_problemas(user_id, created_at desc, id);
create index incidencia_problemas_plataforma on public.incidencia_problemas(plataforma_id);
create index incidencia_imagenes_user on public.incidencia_imagenes(user_id);
create index incidencias_carga on public.incidencias(user_id, created_at desc, id);
create index incidencias_cliente on public.incidencias(cliente_id);
create index incidencias_suscripcion on public.incidencias(suscripcion_id);
create index incidencias_cuenta on public.incidencias(cuenta_id);
create index incidencias_problema on public.incidencias(problema_id);
do $$ declare t text; begin
  foreach t in array array['incidencia_problemas','incidencia_imagenes','incidencias'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('create policy "ver datos de mi cuenta" on public.%I for select to authenticated using (user_id = (select cuenta_id()))', t);
    execute format('create policy "crear si no soy lector" on public.%I for insert to authenticated with check (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')', t);
    execute format('create policy "editar si no soy lector" on public.%I for update to authenticated using (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'') with check (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')', t);
    execute format('create policy "eliminar si no soy lector" on public.%I for delete to authenticated using (user_id = (select cuenta_id()) and (select mi_rol()) <> ''lector'')', t);
  end loop;
  foreach t in array array['incidencia_problemas','incidencias'] loop
    execute format('create trigger zz_cambios after insert or update or delete on public.%I for each row execute function cambios_guarda()', t);
    execute format('alter publication supabase_realtime add table public.%I', t);
  end loop;
end $$;

-- Problemas iniciales
with d as (select distinct user_id from plataformas), v(pf, orden, titulo, tv, reubicar, pasos, mensaje) as (values
 ('Netflix',1,'Tu TV no forma parte del Hogar con Netflix',array['Actualizar Hogar','Estoy de viaje'],false,E'Envíale el mensaje con la imagen.\nEl código vence a los 15 minutos.',E'¡Hola {nombre}! Para quitar ese aviso en tu TV:\n\n1. Elige Estoy de viaje.\n2. Elige Enviar Email.\n3. Entra al Portal, app.marketitech.com. Ahí te sale el botón para ver tu código.\n4. Escribe los 4 números en tu TV.\n\nEl código vence en 15 minutos.'),
 ('Netflix',2,'Hay demasiadas personas usando tu cuenta',null,false,E'Revisa quién está usando más de un dispositivo.\nCiérrale la sesión al dispositivo que sobra.',E'¡Hola {nombre}! Ya liberamos tu cuenta de Netflix. Cierra la app, espera 10 minutos y ábrela de nuevo.\n\nRecuerda usar tu perfil en un solo dispositivo a la vez.'),
 ('HBO',1,'Suscríbete para seguir disfrutando',array['Estoy en casa','Estoy de viaje'],false,'Envíale el mensaje con la imagen.',E'¡Hola {nombre}! Para quitar ese aviso en HBO:\n\n1. Elige Estoy de viaje.\n2. Entra al Portal, app.marketitech.com. Ahí te sale el código.\n3. Escríbelo en la app.'),
 ('HBO',2,'Has indicado… demasiadas veces',null,true,E'Este aviso no tiene solución en la misma cuenta.\nReubica al cliente en otra cuenta del mismo plan y luego envíale el mensaje.',E'¡Hola {nombre}! Ese aviso no se puede quitar en tu cuenta anterior, así que te pasamos a una cuenta nueva de {plataforma} del mismo plan.\n\nCierra sesión en la app y entra con los datos nuevos. Los ves en el Portal: app.marketitech.com'),
 ('Disney+',1,'Este televisor no parece formar parte del hogar',array['Cambiar hogar','Estoy fuera de casa'],false,'Envíale el mensaje con la imagen.',E'¡Hola {nombre}! Para quitar ese aviso en Disney+:\n\n1. Elige Estoy fuera de casa.\n2. Entra al Portal, app.marketitech.com. Ahí te sale el código.\n3. Escríbelo en la app.'),
 ('Disney+',2,'No puedes indicar… más veces',null,true,E'Este aviso no tiene solución en la misma cuenta.\nReubica al cliente en otra cuenta del mismo plan y luego envíale el mensaje.',E'¡Hola {nombre}! Ese aviso no se puede quitar en tu cuenta anterior, así que te pasamos a una cuenta nueva de {plataforma} del mismo plan.\n\nCierra sesión en la app y entra con los datos nuevos. Los ves en el Portal: app.marketitech.com'),
 ('Spotify',1,'Perdió el Premium',null,false,E'Revisa si sigue en el plan.\nSi no está, envíale una invitación nueva.',E'¡Hola {nombre}! Te enviamos una invitación nueva a Spotify Premium. Ábrela, inicia sesión con tu cuenta y acéptala.'),
 ('Spotify',2,'No puede unirse al plan',null,false,E'Busca la dirección que tiene registrada el plan.\nEscríbela al final del mensaje antes de enviarlo.',E'¡Hola {nombre}! Abre la invitación de Spotify y, cuando te pida la dirección, escribe exactamente esta:\n\n'))
insert into public.incidencia_problemas(user_id, plataforma_id, titulo, pasos, mensaje, reubicar, tv, orden)
select p.user_id, p.id, v.titulo, v.pasos, v.mensaje, v.reubicar, v.tv, v.orden from v join plataformas p on p.nombre = v.pf
union all select p.user_id, p.id, 'Contraseña incorrecta', 'Envíale los datos de acceso actuales.',
  E'¡Hola {nombre}! {datos}\n\nCópialos tal cual, sin espacios. Cuéntame si pudiste entrar.', false, null, 8 from plataformas p where p.tipo <> 'correo' and p.nombre <> 'Spotify'
union all select p.user_id, p.id, 'No aparece su perfil', E'Entra a la cuenta y revisa si el perfil existe.\nSi lo borraron, créalo de nuevo con su nombre.',
  '¡Hola {nombre}! Ya revisamos tu perfil de {plataforma}. Cierra la app, ábrela de nuevo y elige el perfil {perfil}.', false, null, 9 from plataformas p where p.tipo <> 'correo' and p.nombre not in ('Spotify','YouTube')
union all select d.user_id, null, 'No puede entrar', E'Esta suscripción está Cancelada: por eso no entra.\nOfrécele activarla de nuevo.',
  '¡Hola {nombre}! Tu suscripción de {plataforma} no está activa, por eso no puedes entrar. ¿Quieres que la activemos de nuevo?', false, null, 1 from d;

-- La app comprueba que no le falten filas de las tablas nuevas
do $$ declare f text := pg_get_functiondef('public.cambios_desde(text,boolean)'::regprocedure); a text := '''encuestas'', (select count(*) from encuestas)'; begin
  if position(a in f) = 0 then raise exception 'cambios_desde cambió: revisar el conteo'; end if;
  execute replace(f, a, a || ', ''incidencia_problemas'', (select count(*) from incidencia_problemas), ''incidencias'', (select count(*) from incidencias)');
end $$;
