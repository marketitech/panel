-- 30 · Portal de clientes: el cliente pide otra cuenta (solo Disney+ y HBO)
-- Si la cuenta del cliente falla, desde el portal puede pedir otra: se le asigna al instante un perfil Disponible
-- del mismo plan en otra cuenta, con la letra del perfil como nombre. Reglas:
--   · solo Disney+ y HBO · siempre del mismo plan · nunca la misma cuenta
--   · 1 vez cada 30 días por plataforma · solo clientes al día (sin días en mora ni deudas en mora)
-- Cada solicitud queda en portal_solicitudes (Utilidades → Reubicar → Solicitudes del portal) con dos tareas
-- para el equipo: quitar el acceso a la cuenta anterior y ponerle el nombre al perfil nuevo.

create table if not exists public.portal_solicitudes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,                                   -- dueño del panel (la cuenta del negocio)
  created_at timestamptz not null default now(),
  cliente_id uuid references public.clientes(id) on delete set null,
  suscripcion_id uuid references public.suscripciones(id) on delete set null,
  plataforma text,
  cuenta_origen uuid references public.cuentas(id) on delete set null,
  perfil_origen text,
  id_origen text,
  cuenta_destino uuid references public.cuentas(id) on delete set null,
  perfil_destino text,
  id_destino text,
  sin_cupo boolean not null default false,                 -- no había cupo: el equipo la reubica a mano
  acceso_quitado boolean not null default false,
  perfil_nombrado boolean not null default false,
  reubicada boolean not null default false,                -- solo para las sin cupo
  resuelta_en timestamptz,
  resuelta_por text
);
create index if not exists portal_solicitudes_carga on public.portal_solicitudes (user_id, created_at desc, id);
create index if not exists portal_solicitudes_cliente on public.portal_solicitudes (cliente_id, plataforma, created_at desc);
alter table public.portal_solicitudes enable row level security;
drop policy if exists "ver datos de mi cuenta" on public.portal_solicitudes;
create policy "ver datos de mi cuenta" on public.portal_solicitudes for select using (user_id = (select cuenta_id()));
drop policy if exists "editar si no soy lector" on public.portal_solicitudes;
create policy "editar si no soy lector" on public.portal_solicitudes for update using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "eliminar si no soy lector" on public.portal_solicitudes;
create policy "eliminar si no soy lector" on public.portal_solicitudes for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
do $$ begin
  alter publication supabase_realtime add table public.portal_solicitudes;
exception when others then null; end $$;

-- Fecha de hoy en Colombia (Supabase usa UTC)
create or replace function portal_hoy() returns date language sql stable as $$
  select (now() at time zone 'America/Bogota')::date;
$$;

-- ID de la cuenta como se ve en el panel (por ejemplo D214)
create or replace function portal_cid(cta uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(a.codigo, upper(left(p.nombre,1)) || coalesce(substring(split_part(a.email,'@',1) from '\d+'), a.num::text))
  from cuentas a left join planes pl on pl.id = a.plan_id left join plataformas p on p.id = coalesce(a.plataforma_id, pl.plataforma_id)
  where a.id = cta;
$$;

-- Plataforma de una suscripción y si aplica la opción (Disney+ o HBO)
create or replace function portal_plat(sid uuid) returns text language sql stable security definer set search_path = public as $$
  select p.nombre from suscripciones s join cuentas a on a.id = s.cuenta_id
    left join planes pl on pl.id = coalesce(s.plan_id, a.plan_id)
    left join plataformas p on p.id = coalesce(a.plataforma_id, pl.plataforma_id)
  where s.id = sid;
$$;

-- Estado de la opción "Pedir otra cuenta" para una suscripción del cliente:
--   no_aplica · puede · mora · reciente (ya pidió hace poco: no se le muestra el plazo) · pendiente (sin cupo, esperando al equipo)
create or replace function portal_otra_info(cli uuid, sid uuid) returns json
language plpgsql stable security definer set search_path = public as $$
declare pf text := portal_plat(sid); u record;
begin
  if pf is null or not (pf ilike '%disney%' or pf ilike '%hbo%') then return json_build_object('estado','no_aplica'); end if;
  if not exists (select 1 from suscripciones where id = sid and cliente_id = cli and estado in ('activa','gratis')) then
    return json_build_object('estado','no_aplica'); end if;
  if exists (select 1 from suscripciones where cliente_id = cli and estado in ('activa','por cancelar') and proximo_cobro < portal_hoy())
     or exists (select 1 from deudas where cliente_id = cli and tipo = 'por cobrar' and estado = 'en mora' and registrado is not false) then
    return json_build_object('estado','mora'); end if;
  select * into u from portal_solicitudes where cliente_id = cli and plataforma = pf and created_at > now() - interval '30 days' order by created_at desc limit 1;
  if found then
    if u.sin_cupo and not u.reubicada then return json_build_object('estado','pendiente'); end if;
    return json_build_object('estado','reciente');   -- al cliente no se le dice el plazo ni la fecha
  end if;
  return json_build_object('estado','puede');
end; $$;

-- Lo que ve el cliente al entrar (ahora con sid y la opción Pedir otra cuenta)
create or replace function portal_datos() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'nombre', c.nombre,
    'debe_cambiar', pc.debe_cambiar,
    'suscripciones', coalesce((
      select json_agg(x order by x->>'plataforma', x->>'id') from (
        select json_build_object(
          'sid', s.id,
          'plataforma', p.nombre, 'color', p.color,
          'id', coalesce(a.codigo, upper(left(p.nombre,1)) || coalesce(substring(split_part(a.email,'@',1) from '\d+'), a.num::text)) || coalesce(s.perfil_id,''),
          'perfil', s.perfil, 'plan', pl.nombre, 'estado', s.estado, 'proximo_cobro', s.proximo_cobro,
          'monto', s.monto, 'periodicidad', s.periodicidad,
          'acceso', not coalesce(pl.portal_oculto, false),
          'propia', coalesce(pl.portal_propia, false),
          'email', case when not coalesce(pl.portal_oculto, false) then a.email end,
          'clave', case when not coalesce(pl.portal_oculto, false) then a.clave end,
          'otra', portal_otra_info(pc.cliente_id, s.id)) x
        from suscripciones s
        join cuentas a on a.id = s.cuenta_id
        left join planes pl on pl.id = coalesce(s.plan_id, a.plan_id)
        left join plataformas p on p.id = coalesce(a.plataforma_id, pl.plataforma_id)
        where s.cliente_id = pc.cliente_id and s.estado in ('activa','gratis')) y), '[]'::json))
  from portal_clientes pc join clientes c on c.id = pc.cliente_id
  where pc.user_id = auth.uid();
$$;

-- El cliente pide otra cuenta. Devuelve {ok:true, id} si se asignó, {ok:false, estado:'sin_cupo'} si quedó pendiente,
-- o un error con el motivo (mora, reciente, no_aplica).
create or replace function portal_otra_cuenta(sid uuid) returns json
language plpgsql security definer set search_path = public as $$
declare cli uuid; s record; a0 record; d record; inf json; pf text; o0 text; o1 text; nota text; dueno uuid; pn text;
begin
  select cliente_id into cli from portal_clientes where user_id = auth.uid();
  if cli is null then raise exception 'Solo para clientes del portal.'; end if;
  select * into s from suscripciones where id = sid and cliente_id = cli for update;
  if not found or s.cuenta_id is null then raise exception 'No encontramos esta suscripción.'; end if;
  inf := portal_otra_info(cli, sid);
  if inf->>'estado' <> 'puede' then return json_build_object('ok', false, 'estado', inf->>'estado'); end if;
  pf := portal_plat(sid); dueno := s.user_id;
  select * into a0 from cuentas where id = s.cuenta_id;
  select lower(trim(nombre)) into pn from planes where id = a0.plan_id;
  o0 := portal_cid(a0.id) || coalesce(s.perfil_id, '');

  -- Perfil destino: Disponible del mismo plan de cuenta, misma plataforma, otra cuenta activa.
  -- No usa perfiles que esperan que el equipo le quite el acceso a otro cliente (solicitudes pendientes).
  -- Orden (como la Recomendada de Reubicar): más usuarios activos, queda llena, no renueva en 7 días, menos por cancelar.
  select x.*, b.renovacion into d
  from suscripciones x join cuentas b on b.id = x.cuenta_id
  left join planes bp on bp.id = b.plan_id
  where x.user_id = dueno and x.estado = 'disponible' and x.cuenta_id <> s.cuenta_id
    and coalesce(b.estado, '') <> 'inactiva'
    and coalesce(b.plataforma_id, bp.plataforma_id) is not distinct from coalesce(a0.plataforma_id, (select plataforma_id from planes where id = a0.plan_id))
    and lower(trim(bp.nombre)) = pn
    and not exists (select 1 from portal_solicitudes q where q.cuenta_origen = x.cuenta_id and q.perfil_origen is not distinct from x.perfil_id
                    and not q.sin_cupo and not q.acceso_quitado)
  order by (select count(*) from suscripciones y where y.cuenta_id = x.cuenta_id and y.estado = 'activa') desc,
    ((select count(*) from suscripciones y where y.cuenta_id = x.cuenta_id and y.estado = 'disponible') = 1) desc,
    (b.renovacion is not null and b.renovacion <= portal_hoy() + 7) asc,
    (select count(*) from suscripciones y where y.cuenta_id = x.cuenta_id and y.estado = 'por cancelar') asc,
    x.perfil_id
  limit 1
  for update of x skip locked;

  if not found then
    insert into portal_solicitudes (user_id, cliente_id, suscripcion_id, plataforma, cuenta_origen, perfil_origen, id_origen, sin_cupo)
    values (dueno, cli, s.id, pf, a0.id, s.perfil_id, o0, true);
    return json_build_object('ok', false, 'estado', 'sin_cupo');
  end if;

  o1 := portal_cid(d.cuenta_id) || coalesce(d.perfil_id, '');
  nota := 'Reubicado de ' || o0 || ' · ' || to_char(portal_hoy(), 'DD/MM/YY') || ' (solicitud del portal)';
  update suscripciones set cuenta_id = d.cuenta_id, perfil_id = d.perfil_id, perfil_clave = d.perfil_clave,
    plan_id = coalesce(s.plan_id, a0.plan_id), perfil = d.perfil_id, regla_estado = null,
    notas = case when coalesce(s.notas, '') <> '' then nota || ' | ' || s.notas else nota end
  where id = s.id;
  delete from suscripciones where id = d.id;
  -- El perfil anterior queda Disponible, con una nota para que el equipo le quite el acceso al cliente
  insert into suscripciones (user_id, cliente_id, cuenta_id, perfil_id, perfil_clave, perfil, estado, monto, periodicidad, plan_id, inicio, proximo_cobro, notas, por)
  values (dueno, null, a0.id, s.perfil_id, s.perfil_clave, null, 'disponible', 0, 'mensual', null, null, null,
    'Quitar acceso al cliente anterior (solicitud del portal ' || to_char(portal_hoy(), 'DD/MM/YY') || ')', 'Portal de clientes');
  insert into reubicaciones (user_id, fecha, suscripcion_id, cliente_id, cuenta_origen, perfil_origen, cuenta_destino, perfil_destino, id_origen, id_destino, clave_cambiada, motivo, por)
  values (dueno, portal_hoy(), s.id, cli, a0.id, s.perfil_id, d.cuenta_id, d.perfil_id, o0, o1, false, 'Solicitud del cliente (portal)', 'Portal de clientes');
  insert into portal_solicitudes (user_id, cliente_id, suscripcion_id, plataforma, cuenta_origen, perfil_origen, id_origen, cuenta_destino, perfil_destino, id_destino)
  values (dueno, cli, s.id, pf, a0.id, s.perfil_id, o0, d.cuenta_id, d.perfil_id, o1);
  return json_build_object('ok', true, 'id', o1, 'perfil', d.perfil_id);
end; $$;

revoke execute on function portal_otra_info(uuid, uuid), portal_cid(uuid), portal_plat(uuid) from public, anon, authenticated;
revoke execute on function portal_otra_cuenta(uuid), portal_datos() from public, anon;
grant execute on function portal_otra_cuenta(uuid), portal_datos() to authenticated;
