-- 59 · Códigos: los correos de Netflix, HBO y Disney+ con códigos o enlaces de hogar se leen de los buzones de Office 365
-- (función "codigos" en supabase/functions) y el cliente ve el suyo en el Portal.
-- Netflix trae el nombre del perfil: se asigna solo a esa suscripción. HBO y Disney+ no lo traen: el cliente avisa en el Portal que lo pidió
-- y ve los códigos que lleguen a su cuenta mientras espera. Los de contraseña, inicio de sesión y verificación de Netflix son solo para el equipo.
create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Buzones conectados. El permiso de Microsoft se guarda cifrado en Vault; aquí solo queda su referencia.
create table public.buzones(
  id uuid primary key default gen_random_uuid(), user_id uuid not null, created_at timestamptz not null default now(),
  email text not null, estado text not null default 'conectado' check (estado in ('conectado','error')),
  leido_en timestamptz, error text, conectado_por text, secreto uuid, unique(user_id, email));
alter table public.buzones enable row level security;
revoke all on public.buzones from anon, authenticated;
grant select (id, user_id, created_at, email, estado, leido_en, error, conectado_por) on public.buzones to authenticated;
create policy "ver datos de mi cuenta" on public.buzones for select to authenticated using (user_id = (select cuenta_id()));

-- Conexiones a medio hacer (entre presionar Conectar y volver de Microsoft). Vencen a los 15 minutos.
create table public.buzones_estado(estado text primary key, user_id uuid not null, por text, created_at timestamptz not null default now());
alter table public.buzones_estado enable row level security;
revoke all on public.buzones_estado from anon, authenticated;

create table public.codigos(
  id uuid primary key default gen_random_uuid(), user_id uuid not null, created_at timestamptz not null default now(),
  mensaje_id text not null, recibido_en timestamptz not null, vence_en timestamptz not null,
  plataforma_id uuid references public.plataformas(id) on delete set null,
  cuenta_id uuid references public.cuentas(id) on delete set null,
  suscripcion_id uuid references public.suscripciones(id) on delete set null,
  correo text, perfil text, dispositivo text,
  tipo text not null check (tipo in ('hogar','temporal','codigo','ingreso','verificacion','contrasena')),
  codigo text, enlace text, solo_equipo boolean not null default false,
  abierto_en timestamptz, asignado_por text, unique(user_id, mensaje_id));
create index codigos_cuenta on public.codigos(cuenta_id, vence_en);
create index codigos_suscripcion on public.codigos(suscripcion_id);
alter table public.codigos enable row level security;
revoke all on public.codigos from anon, authenticated;
grant select on public.codigos to authenticated;
create policy "ver datos de mi cuenta" on public.codigos for select to authenticated using (user_id = (select cuenta_id()));
create trigger zz_cambios after insert or update or delete on public.codigos for each row execute function cambios_guarda();
alter publication supabase_realtime add table public.codigos;

-- HBO y Disney+: el cliente avisó que pidió un código
create table public.codigos_esperas(
  suscripcion_id uuid primary key references public.suscripciones(id) on delete cascade, desde timestamptz not null, hasta timestamptz not null);
alter table public.codigos_esperas enable row level security;
revoke all on public.codigos_esperas from anon, authenticated;

-- Texto para comparar perfiles: minúsculas, sin tildes ni signos ("Carlos (G)" queda "carlos g")
create function public.cod_norm(t text) returns text language sql immutable set search_path = public as $$
  select trim(regexp_replace(translate(lower(coalesce(t,'')), 'áàäâãéèëêíìïîóòöôõúùüûñç', 'aaaaaeeeeiiiiooooouuuunc'), '[^a-z0-9]+', ' ', 'g'));
$$;

-- Guarda un correo leído y busca su cuenta y su suscripción. Solo la llama el lector.
create function public.codigo_registrar(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare d uuid := (p->>'user_id')::uuid; pla uuid; cta uuid; sus uuid; n int; tx text := cod_norm(p->>'perfil'); r uuid;
  eq boolean := coalesce((p->>'solo_equipo')::boolean, false);
begin
  select id into pla from plataformas where user_id = d and tipo is distinct from 'correo' and nombre ilike (p->>'plataforma') || '%' order by created_at limit 1;
  select a.id into cta from cuentas a where a.user_id = d and a.plataforma_id = pla and lower(trim(a.email)) = lower(trim(p->>'correo'))
    order by (a.estado = 'activa') desc, a.created_at desc limit 1;
  if cta is not null and not eq and tx <> '' then
    select count(*), (array_agg(s.id))[1] into n, sus from suscripciones s
      left join planes pl on pl.id = s.plan_id
      where s.cuenta_id = cta and s.estado in ('activa','gratis') and not coalesce(pl.portal_oculto, false)
        and cod_norm(s.perfil) <> ''
        and tx in (cod_norm(s.perfil), cod_norm(s.perfil_id || ' ' || s.perfil), cod_norm(s.perfil || ' ' || s.perfil_id));
    if n <> 1 then sus := null; end if;
  end if;
  insert into codigos(user_id, mensaje_id, recibido_en, vence_en, plataforma_id, cuenta_id, suscripcion_id, correo, perfil, dispositivo, tipo, codigo, enlace, solo_equipo)
  values (d, p->>'mensaje_id', (p->>'recibido_en')::timestamptz, (p->>'vence_en')::timestamptz, pla, cta, sus, lower(trim(p->>'correo')),
    nullif(trim(p->>'perfil'),''), nullif(trim(p->>'dispositivo'),''), p->>'tipo', p->>'codigo', p->>'enlace', eq)
  on conflict (user_id, mensaje_id) do nothing returning id into r;
  return r;
end $$;

-- Lo que puede ver un cliente ahora: lo suyo de Netflix, y lo de HBO o Disney+ de su cuenta si avisó que lo pidió
create function public.codigos_de(cli uuid) returns table(id uuid, sid uuid)
language sql stable security definer set search_path = public as $$
  select c.id, s.id from codigos c
    join suscripciones s on s.cliente_id = cli and s.estado in ('activa','gratis')
      and (c.suscripcion_id = s.id or (c.suscripcion_id is null and c.tipo = 'codigo' and c.cuenta_id = s.cuenta_id
        and exists (select 1 from codigos_esperas e where e.suscripcion_id = s.id and e.hasta > now() and c.recibido_en >= e.desde)))
    left join planes pl on pl.id = s.plan_id
  where not c.solo_equipo and c.vence_en > now() and not coalesce(pl.portal_oculto, false);
$$;

create function public.portal_codigos() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'activo', exists (select 1 from buzones b where b.user_id = pc.owner_id and b.leido_en > now() - interval '10 minutes'),
    'ahora', now(),
    'esperas', coalesce((select json_agg(json_build_object('sid', e.suscripcion_id, 'hasta', e.hasta)) from codigos_esperas e
      join suscripciones s on s.id = e.suscripcion_id where s.cliente_id = pc.cliente_id and e.hasta > now()), '[]'::json),
    'codigos', coalesce((select json_agg(json_build_object('id', c.id, 'sid', v.sid, 'tipo', c.tipo, 'codigo', c.codigo, 'enlace', c.enlace,
      'dispositivo', c.dispositivo, 'recibido_en', c.recibido_en, 'vence_en', c.vence_en) order by c.recibido_en desc)
      from codigos_de(pc.cliente_id) v join codigos c on c.id = v.id), '[]'::json))
  from portal_clientes pc where pc.user_id = auth.uid();
$$;

-- "Ya lo pedí": desde 3 minutos antes (por si el correo llegó primero) y por 15 minutos
create function public.portal_codigo_espera(sid uuid) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare h timestamptz := now() + interval '15 minutes';
begin
  if not exists (select 1 from suscripciones s join portal_clientes pc on pc.cliente_id = s.cliente_id and pc.user_id = auth.uid()
    join cuentas a on a.id = s.cuenta_id join plataformas p on p.id = a.plataforma_id left join planes pl on pl.id = s.plan_id
    where s.id = sid and s.estado in ('activa','gratis') and not coalesce(pl.portal_oculto, false) and (p.nombre ilike 'hbo%' or p.nombre ilike 'disney%')) then
    raise exception 'No encontramos esta suscripción.'; end if;
  insert into codigos_esperas values (sid, now() - interval '3 minutes', h)
  on conflict (suscripcion_id) do update set desde = case when codigos_esperas.hasta > now() then codigos_esperas.desde else excluded.desde end, hasta = excluded.hasta;
  return h;
end $$;

create function public.portal_codigo_abierto(cid uuid) returns void
language sql security definer set search_path = public as $$
  update codigos c set abierto_en = now() where c.id = cid and c.abierto_en is null
    and exists (select 1 from portal_clientes pc, codigos_de(pc.cliente_id) v where pc.user_id = auth.uid() and v.id = c.id);
$$;

-- El equipo asigna un código que no coincidió con ningún perfil
create function public.codigo_asignar(cid uuid, sid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if mi_rol() in ('lector','cliente') then raise exception 'Tu rol es de solo lectura.'; end if;
  update codigos c set suscripcion_id = sid, asignado_por = auth.jwt()->>'email'
    where c.id = cid and c.user_id = cuenta_id() and not c.solo_equipo
      and exists (select 1 from suscripciones s where s.id = sid and s.user_id = c.user_id and s.cuenta_id = c.cuenta_id and s.estado in ('activa','gratis'));
  if not found then raise exception 'Este código no se puede asignar a esa suscripción.'; end if;
end $$;

-- Permiso de Microsoft: se guarda y se lee solo desde el lector (Vault lo cifra)
create function public.buzon_guardar(p_user uuid, p_email text, p_token text, p_por text) returns uuid
language plpgsql security definer set search_path = public as $$
declare b buzones; s uuid;
begin
  select * into b from buzones where user_id = p_user and email = lower(p_email);
  if b.secreto is not null then perform vault.update_secret(b.secreto, p_token); s := b.secreto;
  else s := vault.create_secret(p_token); end if;
  insert into buzones(user_id, email, secreto, conectado_por) values (p_user, lower(p_email), s, p_por)
  on conflict (user_id, email) do update set secreto = excluded.secreto, estado = 'conectado', error = null, conectado_por = coalesce(excluded.conectado_por, buzones.conectado_por)
  returning id into s;
  return s;
end $$;
create function public.buzones_leer() returns table(id uuid, user_id uuid, email text, leido_en timestamptz, token text)
language sql security definer set search_path = public as $$
  select b.id, b.user_id, b.email, b.leido_en, v.decrypted_secret from buzones b join vault.decrypted_secrets v on v.id = b.secreto;
$$;
create function public.buzon_quitar(bid uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s uuid;
begin
  if mi_rol() <> 'admin' then raise exception 'Solo un administrador puede desconectar un correo.'; end if;
  delete from buzones where id = bid and user_id = cuenta_id() returning secreto into s;
  if s is not null then delete from vault.secrets where id = s; end if;
end $$;

-- Limpieza: al vencer se borran el código y el enlace; a los 30 días, la fila
create function public.codigos_limpiar() returns void
language sql security definer set search_path = public as $$
  update codigos set codigo = null, enlace = null where vence_en < now() - interval '5 minutes' and (codigo is not null or enlace is not null);
  delete from codigos where recibido_en < now() - interval '30 days';
  delete from codigos_esperas where hasta < now() - interval '1 day';
  delete from buzones_estado where created_at < now() - interval '15 minutes';
$$;

-- El lector se llama cada 30 segundos con una clave propia, guardada en Vault
select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'codigos_cron');
create function public.codigos_clave_ok(k text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from vault.decrypted_secrets where name = 'codigos_cron' and decrypted_secret = k);
$$;
create function public.codigos_llamar() returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from buzones where estado = 'conectado' or leido_en is null or leido_en < now() - interval '5 minutes') then return; end if;
  perform net.http_post(url := 'https://ejbvqateictyfycefjtc.supabase.co/functions/v1/codigos/leer',
    headers := jsonb_build_object('content-type', 'application/json', 'x-clave', (select decrypted_secret from vault.decrypted_secrets where name = 'codigos_cron')),
    body := '{}'::jsonb, timeout_milliseconds := 25000);
end $$;

do $$ declare f text; begin
  foreach f in array array['codigo_registrar(jsonb)','codigos_de(uuid)','buzon_guardar(uuid,text,text,text)','buzones_leer()','codigos_limpiar()','codigos_clave_ok(text)','codigos_llamar()'] loop
    execute 'revoke execute on function public.' || f || ' from public, anon, authenticated'; execute 'grant execute on function public.' || f || ' to service_role'; end loop;
  foreach f in array array['portal_codigos()','portal_codigo_espera(uuid)','portal_codigo_abierto(uuid)','codigo_asignar(uuid,uuid)','buzon_quitar(uuid)'] loop
    execute 'revoke execute on function public.' || f || ' from public, anon'; execute 'grant execute on function public.' || f || ' to authenticated'; end loop;
end $$;
grant all on public.buzones, public.buzones_estado, public.codigos, public.codigos_esperas to service_role;

select cron.schedule('codigos-leer', '30 seconds', 'select public.codigos_llamar()');
select cron.schedule('codigos-limpiar', '*/5 * * * *', 'select public.codigos_limpiar()');
select cron.schedule('codigos-historial', '17 4 * * *', $$delete from cron.job_run_details where end_time < now() - interval '2 days'$$);

-- La app comprueba que no le falte ningún código
create or replace function public.cambios_desde(p_desde text default null, p_conteo boolean default false) returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'dueno', (select cuenta_id()),
    'hasta', pg_snapshot_xmin(pg_current_snapshot())::text,
    'cambios', case when p_desde is null then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('t', g.tabla, 'i', g.i, 'b', g.b)) from (
        select c.tabla, coalesce(jsonb_agg(c.id) filter (where not c.borrado), '[]') i, coalesce(jsonb_agg(c.id) filter (where c.borrado), '[]') b
        from cambios c
        where c.user_id = (select cuenta_id()) and c.tx >= p_desde::xid8 and c.tx < pg_snapshot_xmax(pg_current_snapshot())
        group by c.tabla) g), '[]'::jsonb) end,
    'conteo', case when p_conteo then jsonb_build_object(
      'clientes', (select count(*) from clientes), 'suscripciones', (select count(*) from suscripciones), 'pagos', (select count(*) from pagos),
      'gastos', (select count(*) from gastos), 'deudas', (select count(*) from deudas), 'cancelaciones', (select count(*) from cancelaciones),
      'cuentas', (select count(*) from cuentas), 'plataformas', (select count(*) from plataformas), 'planes', (select count(*) from planes),
      'medios_pago', (select count(*) from medios_pago), 'cuentas_recaudo', (select count(*) from cuentas_recaudo), 'equipo', (select count(*) from equipo),
      'novedades', (select count(*) from novedades), 'actividades', (select count(*) from actividades), 'ofertas', (select count(*) from ofertas),
      'cupones', (select count(*) from cupones), 'oferta_tipos', (select count(*) from oferta_tipos), 'empleados', (select count(*) from empleados),
      'horas_trabajadas', (select count(*) from horas_trabajadas), 'reubicaciones', (select count(*) from reubicaciones),
      'liberaciones', (select count(*) from liberaciones), 'ajustes', (select count(*) from ajustes), 'borrados', (select count(*) from borrados),
      'portal_solicitudes', (select count(*) from portal_solicitudes), 'roles', (select count(*) from roles),
      'revision_reglas', (select count(*) from revision_reglas), 'revisiones', (select count(*) from revisiones), 'saldos', (select count(*) from saldos),
      'codigos', (select count(*) from codigos)) end)
$$;
