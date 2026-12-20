-- 33 · Portal: Reporte de incidencias. Para pedir otra cuenta, el cliente elige el aviso que le sale (problema)
-- y toma una foto del aviso con la cámara dentro del portal (obligatoria). La foto se guarda aparte (portal_fotos)
-- y el equipo la ve en Reubicar → Solicitudes del portal (columna Foto). El portal también recibe el correo del cliente.
alter table public.portal_solicitudes add column if not exists problema text;
create table if not exists public.portal_fotos (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  created_at timestamptz not null default now(),
  solicitud_id uuid references public.portal_solicitudes(id) on delete cascade,
  cliente_id uuid references public.clientes(id) on delete set null,
  foto text not null
);
create index if not exists portal_fotos_solicitud on public.portal_fotos (solicitud_id);
alter table public.portal_fotos enable row level security;
drop policy if exists "ver datos de mi cuenta" on public.portal_fotos;
create policy "ver datos de mi cuenta" on public.portal_fotos for select using (user_id = (select cuenta_id()));

create or replace function portal_datos() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'nombre', c.nombre,
    'debe_cambiar', pc.debe_cambiar,
    'email', nullif(trim(c.email), ''),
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


drop function if exists portal_otra_cuenta(uuid);
create or replace function portal_otra_cuenta(sid uuid, problema text, foto text) returns json
language plpgsql security definer set search_path = public as $$
declare cli uuid; qid uuid; s record; a0 record; d record; inf json; pf text; o0 text; o1 text; nota text; dueno uuid; pn text; cid uuid;
begin
  select cliente_id into cli from portal_clientes where user_id = auth.uid();
  if cli is null then raise exception 'Solo para clientes del portal.'; end if;
  select * into s from suscripciones where id = sid and cliente_id = cli for update;
  if not found or s.cuenta_id is null then raise exception 'No encontramos esta suscripción.'; end if;
  -- Foto del aviso, tomada con la cámara en el portal (obligatoria) y el problema elegido
  if coalesce(trim(problema), '') = '' then raise exception 'Elige el aviso que te sale.'; end if;
  if foto is null or foto not like 'data:image/jpeg;base64,%' or length(foto) > 3000000 then raise exception 'Falta la foto del aviso.'; end if;
  inf := portal_otra_info(cli, sid);
  if inf->>'estado' <> 'puede' then return json_build_object('ok', false, 'estado', inf->>'estado'); end if;
  pf := portal_plat(sid); dueno := s.user_id;
  select * into a0 from cuentas where id = s.cuenta_id;
  select lower(trim(nombre)) into pn from planes where id = a0.plan_id;
  o0 := portal_cid(a0.id) || coalesce(s.perfil_id, '');

  -- Perfil destino: Disponible del mismo plan de cuenta, misma plataforma, otra cuenta activa.
  -- Orden (como la Recomendada de Reubicar): más usuarios activos, queda llena, no renueva en 7 días, menos por cancelar.
  select x.*, b.renovacion into d
  from suscripciones x join cuentas b on b.id = x.cuenta_id
  left join planes bp on bp.id = b.plan_id
  where x.user_id = dueno and x.estado = 'disponible' and x.cuenta_id <> s.cuenta_id
    and coalesce(b.estado, '') <> 'inactiva'
    and coalesce(b.plataforma_id, bp.plataforma_id) is not distinct from coalesce(a0.plataforma_id, (select plataforma_id from planes where id = a0.plan_id))
    and lower(trim(bp.nombre)) = pn
  order by (select count(*) from suscripciones y where y.cuenta_id = x.cuenta_id and y.estado = 'activa') desc,
    ((select count(*) from suscripciones y where y.cuenta_id = x.cuenta_id and y.estado = 'disponible') = 1) desc,
    (b.renovacion is not null and b.renovacion <= portal_hoy() + 7) asc,
    (select count(*) from suscripciones y where y.cuenta_id = x.cuenta_id and y.estado = 'por cancelar') asc,
    x.perfil_id
  limit 1
  for update of x skip locked;

  if not found then
    insert into portal_solicitudes (user_id, cliente_id, suscripcion_id, plataforma, cuenta_origen, perfil_origen, id_origen, sin_cupo, problema)
    values (dueno, cli, s.id, pf, a0.id, s.perfil_id, o0, true, trim(problema)) returning id into qid;
    insert into portal_fotos (user_id, solicitud_id, cliente_id, foto) values (dueno, qid, cli, foto);
    return json_build_object('ok', false, 'estado', 'sin_cupo');
  end if;

  o1 := portal_cid(d.cuenta_id) || coalesce(d.perfil_id, '');
  nota := 'Reubicado de ' || o0 || ' · ' || to_char(portal_hoy(), 'DD/MM/YY') || ' (solicitud del portal)';
  update suscripciones set cuenta_id = d.cuenta_id, perfil_id = d.perfil_id, perfil_clave = d.perfil_clave,
    plan_id = coalesce(s.plan_id, a0.plan_id), perfil = d.perfil_id, regla_estado = null,
    notas = case when coalesce(s.notas, '') <> '' then nota || ' | ' || s.notas else nota end
  where id = s.id;
  delete from suscripciones where id = d.id;
  -- El perfil anterior queda en C a nombre del cliente (sin Día de pago), con su cancelación
  insert into suscripciones (user_id, cliente_id, cuenta_id, perfil_id, perfil_clave, perfil, estado, monto, periodicidad, plan_id, inicio, proximo_cobro, notas, por)
  values (dueno, cli, a0.id, s.perfil_id, s.perfil_clave, s.perfil, 'por cancelar', 0, coalesce(s.periodicidad, 'mensual'), coalesce(s.plan_id, a0.plan_id), portal_hoy(), null,
    'Reubicado a ' || o1 || ' (S' || lpad(s.num::text, 4, '0') || ') · ' || to_char(portal_hoy(), 'DD/MM/YY') || ' (solicitud del portal)', 'Portal de clientes')
  returning id into cid;
  insert into cancelaciones (user_id, cliente_id, suscripcion_id, fecha, motivo, detalle, estado, por)
  values (dueno, cli, cid, portal_hoy(), 'Problemas con la cuenta',
    'Reubicado a ' || o1 || ' (S' || lpad(s.num::text, 4, '0') || ') · pedido desde el portal', 'por cancelar', 'Portal de clientes');
  insert into reubicaciones (user_id, fecha, suscripcion_id, cliente_id, cuenta_origen, perfil_origen, cuenta_destino, perfil_destino, id_origen, id_destino, clave_cambiada, motivo, por)
  values (dueno, portal_hoy(), s.id, cli, a0.id, s.perfil_id, d.cuenta_id, d.perfil_id, o0, o1, false, 'Solicitud del cliente (portal)', 'Portal de clientes');
  insert into portal_solicitudes (user_id, cliente_id, suscripcion_id, plataforma, cuenta_origen, perfil_origen, id_origen, cuenta_destino, perfil_destino, id_destino, problema)
  values (dueno, cli, s.id, pf, a0.id, s.perfil_id, o0, d.cuenta_id, d.perfil_id, o1, trim(problema)) returning id into qid;
  insert into portal_fotos (user_id, solicitud_id, cliente_id, foto) values (dueno, qid, cli, foto);
  return json_build_object('ok', true, 'id', o1, 'perfil', d.perfil_id);
end; $$;

revoke execute on function portal_otra_cuenta(uuid, text, text), portal_datos() from public, anon;
grant execute on function portal_otra_cuenta(uuid, text, text), portal_datos() to authenticated;
