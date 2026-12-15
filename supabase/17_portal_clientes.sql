-- 17 · Portal de clientes (app.marketitech.com/clientes)
-- Cada cliente entra con su cédula. La primera contraseña es un número aleatorio de 6 dígitos (se ve en el panel) y al entrar debe cambiarla.
-- Un cliente solo ve sus propias suscripciones activas y nunca tiene acceso al panel interno.

create table if not exists portal_clientes (
  user_id uuid primary key references auth.users on delete cascade,
  owner_id uuid not null references auth.users on delete cascade,
  cliente_id uuid not null unique references clientes on delete cascade,
  usuario text not null unique,
  debe_cambiar boolean not null default true,
  clave_inicial text,
  creado_en timestamptz not null default now(),
  ultimo_ingreso timestamptz
);
alter table portal_clientes enable row level security;
drop policy if exists "equipo ve accesos" on portal_clientes;
create policy "equipo ve accesos" on portal_clientes for select using (owner_id = cuenta_id());

-- Por plan: planes donde el portal NO muestra el correo ni la contraseña de la cuenta (al inicio Oro, Econo y Plan Z)
alter table planes add column if not exists portal_oculto boolean not null default false;
update planes set portal_oculto = true where lower(nombre) in ('oro','econo','plan z');
-- Planes que son la cuenta propia del cliente: no tenemos sus datos y el portal lo explica (al inicio Oro, Plan Y y Plus)
alter table planes add column if not exists portal_propia boolean not null default false;
update planes set portal_propia = true, portal_oculto = true where lower(nombre) in ('oro','plan y','plus');

-- Un cliente del portal no pertenece a ninguna cuenta del panel: no ve ni cambia nada de las tablas internas
create or replace function cuenta_id() returns uuid
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from portal_clientes where user_id = auth.uid()) then null
    else coalesce((select owner_id from equipo where user_id = auth.uid() and aceptado = true limit 1), auth.uid()) end;
$$;
create or replace function mi_rol() returns text
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from portal_clientes where user_id = auth.uid()) then 'cliente'
    when auth.uid() = cuenta_id() then 'admin'
    else coalesce((select rol from equipo where user_id = auth.uid() and aceptado = true limit 1), 'lector') end;
$$;

-- Usuario de ingreso a partir de la cédula (solo letras y números) y contraseña inicial aleatoria de 6 dígitos
create or replace function portal_usuario(doc text) returns text language sql immutable as $$
  select lower(regexp_replace(coalesce(doc,''), '[^0-9A-Za-z]', '', 'g'));
$$;
create or replace function portal_clave6() returns text language sql volatile set search_path = public, extensions as $$
  select lpad(((('x' || encode(gen_random_bytes(4), 'hex'))::bit(32)::bigint) % 1000000)::text, 6, '0');
$$;

-- Lo que ve el cliente al entrar
create or replace function portal_datos() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'nombre', c.nombre,
    'debe_cambiar', pc.debe_cambiar,
    'suscripciones', coalesce((
      select json_agg(x order by x->>'plataforma', x->>'id') from (
        select json_build_object(
          'plataforma', p.nombre, 'color', p.color,
          'id', coalesce(a.codigo, upper(left(p.nombre,1)) || coalesce(substring(split_part(a.email,'@',1) from '\d+'), a.num::text)) || coalesce(s.perfil_id,''),
          'perfil', s.perfil, 'plan', pl.nombre, 'estado', s.estado, 'proximo_cobro', s.proximo_cobro,
          'acceso', not coalesce(pl.portal_oculto, false),
          'propia', coalesce(pl.portal_propia, false),
          'email', case when not coalesce(pl.portal_oculto, false) then a.email end,
          'clave', case when not coalesce(pl.portal_oculto, false) then a.clave end) x
        from suscripciones s
        join cuentas a on a.id = s.cuenta_id
        left join planes pl on pl.id = coalesce(s.plan_id, a.plan_id)
        left join plataformas p on p.id = coalesce(a.plataforma_id, pl.plataforma_id)
        where s.cliente_id = pc.cliente_id and s.estado in ('activa','gratis')) y), '[]'::json))
  from portal_clientes pc join clientes c on c.id = pc.cliente_id
  where pc.user_id = auth.uid();
$$;

create or replace function portal_ingreso() returns void
language sql security definer set search_path = public as $$
  update portal_clientes set ultimo_ingreso = now() where user_id = auth.uid();
$$;
create or replace function portal_clave_cambiada() returns void
language sql security definer set search_path = public as $$
  update portal_clientes set debe_cambiar = false, clave_inicial = null where user_id = auth.uid();
$$;

-- Crea el acceso de los clientes elegidos (solo administradores). Devuelve cuántos se crearon.
create or replace function portal_crear_accesos(ids uuid[]) returns integer
language plpgsql security definer set search_path = public, extensions as $$
declare r record; uid uuid; em text; k text; n integer := 0;
begin
  if mi_rol() <> 'admin' then raise exception 'Solo un administrador puede crear accesos.'; end if;
  for r in select c.id, portal_usuario(c.documento) u
    from clientes c where c.id = any(ids) and c.user_id = cuenta_id()
      and not exists (select 1 from portal_clientes pc where pc.cliente_id = c.id) loop
    if r.u = '' or exists (select 1 from portal_clientes where usuario = r.u) then continue; end if;
    uid := gen_random_uuid(); em := r.u || '@clientes.marketitech.com'; k := portal_clave6();
    if exists (select 1 from auth.users where email = em) then continue; end if;
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, email_change, email_change_token_new, recovery_token)
    values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em, crypt(k, gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}', '{"portal":true}', now(), now(), '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), uid, uid::text, jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true), 'email', null, now(), now());
    insert into portal_clientes (user_id, owner_id, cliente_id, usuario, clave_inicial) values (uid, cuenta_id(), r.id, r.u, k);
    n := n + 1;
  end loop;
  return n;
end; $$;

-- Le da al cliente una nueva clave aleatoria de 6 dígitos (por si olvidó la suya). Solo administradores.
drop function if exists portal_restablecer(uuid);
create or replace function portal_restablecer(cid uuid) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare u uuid; k text := portal_clave6();
begin
  if mi_rol() <> 'admin' then raise exception 'Solo un administrador puede restablecer contraseñas.'; end if;
  select user_id into u from portal_clientes where cliente_id = cid and owner_id = cuenta_id();
  if u is null then raise exception 'Este cliente no tiene acceso al portal.'; end if;
  update auth.users set encrypted_password = crypt(k, gen_salt('bf')), updated_at = now() where id = u;
  update portal_clientes set debe_cambiar = true, clave_inicial = k where user_id = u;
  return k;
end; $$;

-- Quita el acceso al portal de un cliente. Solo administradores.
create or replace function portal_quitar(cid uuid) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  if mi_rol() <> 'admin' then raise exception 'Solo un administrador puede quitar accesos.'; end if;
  select user_id into u from portal_clientes where cliente_id = cid and owner_id = cuenta_id();
  if u is not null then delete from auth.users where id = u; end if;
end; $$;

drop function if exists portal_celular(text);
revoke execute on function portal_clave6() from public, anon, authenticated;
revoke execute on function portal_datos(), portal_ingreso(), portal_clave_cambiada(), portal_crear_accesos(uuid[]), portal_restablecer(uuid), portal_quitar(uuid) from public, anon;
grant execute on function portal_datos(), portal_ingreso(), portal_clave_cambiada(), portal_crear_accesos(uuid[]), portal_restablecer(uuid), portal_quitar(uuid) to authenticated;
