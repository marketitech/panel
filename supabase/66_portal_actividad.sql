-- 66 · Usuarios → Portal → Actividad: qué toca cada cliente en el Portal. Solo lo ven los administradores y no genera avisos.
-- Solo va lo que el cliente hace en el Portal: lo que dicen los correos de Netflix (hogar confirmado) no se guarda aquí.
-- Lo repetido en poco tiempo (30 minutos al entrar, 10 en lo demás) suma en veces y no crea otra fila.
create table public.portal_actividad(
  id uuid primary key default gen_random_uuid(), user_id uuid not null, created_at timestamptz not null default now(),
  cliente_id uuid not null references public.clientes(id) on delete cascade,
  accion text not null check (accion in ('entro','clave_ver','clave_copio','correo_copio','codigo_copio','codigo_abrio','hogar_abrio','problema','cuenta_nueva','clave_portal')),
  cuenta_id uuid references public.cuentas(id) on delete set null,
  ref text,                                      -- ID del perfil en ese momento (N104A): si luego lo reubican, aquí no cambia
  detalle text check (length(detalle) <= 300),
  primera boolean not null default false,        -- primer ingreso del cliente
  veces int not null default 1, ultima_en timestamptz not null default now());
create index portal_actividad_carga on public.portal_actividad(user_id, created_at desc, id);
create index portal_actividad_cliente on public.portal_actividad(cliente_id, created_at desc);
create index portal_actividad_cuenta on public.portal_actividad(cuenta_id);
alter table public.portal_actividad enable row level security;
revoke all on public.portal_actividad from anon, authenticated;
grant select on public.portal_actividad to authenticated;
create policy "solo administradores" on public.portal_actividad for select to authenticated using (user_id = (select cuenta_id()) and (select mi_rol()) = 'admin');

-- Lo que avisa el Portal. Solo acepta estas acciones y solo de las suscripciones del propio cliente
create function public.portal_actividad_guardar(p_accion text, p_sid uuid default null, p_detalle text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pc portal_clientes; s suscripciones; r text; d text := left(nullif(trim(p_detalle), ''), 200);
begin
  select * into pc from portal_clientes where user_id = auth.uid() for update;
  if not found or p_accion is null or p_accion not in ('entro','clave_ver','clave_copio','correo_copio','problema','clave_portal') then return; end if;
  if p_accion in ('clave_ver','clave_copio','correo_copio','problema') then
    select * into s from suscripciones where id = p_sid and cliente_id = pc.cliente_id;
    if not found then return; end if;
    r := portal_cid(s.cuenta_id) || coalesce(s.perfil_id, '');
  end if;
  if p_accion = 'entro' then update portal_clientes set ultimo_ingreso = now() where user_id = pc.user_id; end if;
  update portal_actividad set veces = veces + 1, ultima_en = now(), detalle = coalesce(d, detalle) where id = (
    select id from portal_actividad where cliente_id = pc.cliente_id and accion = p_accion and ref is not distinct from r
      and (p_accion = 'entro' or detalle is not distinct from d)
      and ultima_en > now() - case when p_accion = 'entro' then interval '30 minutes' else interval '10 minutes' end
    order by created_at desc limit 1);
  if found then return; end if;
  -- Tope por cliente, para que nadie pueda llenar la tabla
  if (select count(*) from portal_actividad where cliente_id = pc.cliente_id and created_at > now() - interval '1 day') >= 200 then return; end if;
  insert into portal_actividad(user_id, cliente_id, accion, cuenta_id, ref, detalle, primera)
  values (pc.owner_id, pc.cliente_id, p_accion, s.cuenta_id, r, d, p_accion = 'entro' and pc.ultimo_ingreso is null);
end $$;
revoke execute on function public.portal_actividad_guardar(text,uuid,text) from public, anon;
grant execute on function public.portal_actividad_guardar(text,uuid,text) to authenticated;

-- Ingreso y cambio de contraseña: pasan por la misma función
create or replace function public.portal_ingreso() returns void
language sql security definer set search_path = public as $$ select portal_actividad_guardar('entro'); $$;
create or replace function public.portal_clave_cambiada() returns void
language sql security definer set search_path = public as $$
  update portal_clientes set debe_cambiar = false, clave_inicial = null where user_id = auth.uid();
  select portal_actividad_guardar('clave_portal');
$$;

-- Códigos: al copiar el código o tocar su botón
create function public.portal_actividad_codigo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into portal_actividad(user_id, created_at, ultima_en, cliente_id, accion, cuenta_id, ref, detalle)
  select new.user_id, new.created_at, new.created_at, s.cliente_id, case when new.accion = 'copio' then 'codigo_copio' when c.tipo = 'hogar' then 'hogar_abrio' else 'codigo_abrio' end,
    s.cuenta_id, portal_cid(s.cuenta_id) || coalesce(s.perfil_id, ''), case when c.tipo <> 'hogar' then 'Código de ' || p.nombre end
  from suscripciones s join codigos c on c.id = new.codigo_id left join plataformas p on p.id = c.plataforma_id
  where s.id = new.suscripcion_id and s.cliente_id is not null;
  return new;
end $$;
create trigger portal_actividad_codigo after insert on public.codigos_usos for each row execute function public.portal_actividad_codigo();

-- Cuenta nueva: la pide el cliente con su foto del aviso
create function public.portal_actividad_solicitud() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.cliente_id is null then return new; end if;
  insert into portal_actividad(user_id, created_at, ultima_en, cliente_id, accion, cuenta_id, ref, detalle)
  values (new.user_id, new.created_at, new.created_at, new.cliente_id, 'cuenta_nueva', new.cuenta_origen, new.id_origen,
    left(case when new.id_destino is not null then 'La recibió: pasó a ' || new.id_destino else 'No había cupo' end || coalesce(' · "' || new.problema || '"', ''), 300));
  return new;
end $$;
create trigger portal_actividad_solicitud after insert on public.portal_solicitudes for each row execute function public.portal_actividad_solicitud();
revoke execute on function public.portal_actividad_codigo(), public.portal_actividad_solicitud() from public, anon, authenticated;

-- Lo que ya se sabía: el último ingreso de cada cliente, las cuentas nuevas pedidas y los códigos usados
insert into portal_actividad(user_id, created_at, ultima_en, cliente_id, accion)
select owner_id, ultimo_ingreso, ultimo_ingreso, cliente_id, 'entro' from portal_clientes where ultimo_ingreso is not null;
insert into portal_actividad(user_id, created_at, ultima_en, cliente_id, accion, cuenta_id, ref, detalle)
select user_id, created_at, created_at, cliente_id, 'cuenta_nueva', cuenta_origen, id_origen,
  left(case when id_destino is not null then 'La recibió: pasó a ' || id_destino else 'No había cupo' end || coalesce(' · "' || problema || '"', ''), 300)
from portal_solicitudes where cliente_id is not null;
insert into portal_actividad(user_id, created_at, ultima_en, cliente_id, accion, cuenta_id, ref, detalle)
select u.user_id, u.created_at, u.created_at, s.cliente_id, case when u.accion = 'copio' then 'codigo_copio' when c.tipo = 'hogar' then 'hogar_abrio' else 'codigo_abrio' end,
  s.cuenta_id, portal_cid(s.cuenta_id) || coalesce(s.perfil_id, ''), case when c.tipo <> 'hogar' then 'Código de ' || p.nombre end
from codigos_usos u join suscripciones s on s.id = u.suscripcion_id join codigos c on c.id = u.codigo_id left join plataformas p on p.id = c.plataforma_id where s.cliente_id is not null;
