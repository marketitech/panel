-- 31 · Al reubicar, el perfil anterior queda en C (Por cancelar) con su cancelación, en vez de quedar Disponible.
-- La misma suscripción (con sus ingresos y su Día de pago) pasa al perfil nuevo. En el perfil anterior se crea una fila nueva
-- en C a nombre del cliente, sin Día de pago (no cuenta para mora), con una cancelación "Problemas con la cuenta" que dice a dónde
-- se reubicó. El equipo la da de baja con Liberar cupo, como cualquier C: así el perfil no se vende antes de quitarle el acceso.
-- Aplica a la solicitud del portal (aquí) y a Reubicar en el panel (acceso/index.html).
create or replace function portal_otra_cuenta(sid uuid) returns json
language plpgsql security definer set search_path = public as $$
declare cli uuid; s record; a0 record; d record; inf json; pf text; o0 text; o1 text; nota text; dueno uuid; pn text; cid uuid;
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
  insert into portal_solicitudes (user_id, cliente_id, suscripcion_id, plataforma, cuenta_origen, perfil_origen, id_origen, cuenta_destino, perfil_destino, id_destino)
  values (dueno, cli, s.id, pf, a0.id, s.perfil_id, o0, d.cuenta_id, d.perfil_id, o1);
  return json_build_object('ok', true, 'id', o1, 'perfil', d.perfil_id);
end; $$;
revoke execute on function portal_otra_cuenta(uuid) from public, anon;
grant execute on function portal_otra_cuenta(uuid) to authenticated;
