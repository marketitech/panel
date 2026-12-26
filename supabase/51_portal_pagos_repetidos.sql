-- 51 · Historial de pagos del portal: 'imp' solo marca los ingresos importados que de verdad repiten el valor total del pago
-- (mismo cliente, fecha, cuenta de destino y valor en 2 o más filas). Si las filas juntas suman los precios de sus suscripciones, son pagos separados.
create or replace function public.portal_pagos() returns json
language sql stable security definer set search_path = public as $$
  with yo as (select cliente_id from portal_clientes where user_id = auth.uid()),
  cta as (
    select a.id, p.nombre as plataforma, p.color,
      coalesce(a.codigo, upper(left(p.nombre,1)) || coalesce(substring(split_part(a.email,'@',1) from '\d+'), a.num::text)) as cod
    from cuentas a left join planes pl on pl.id = a.plan_id left join plataformas p on p.id = coalesce(a.plataforma_id, pl.plataforma_id)),
  pg0 as (
    select g.*, substring(g.nota from '^Perfil ([A-Za-z]+[0-9]+[A-Za-z]?)') as pf, coalesce(sx.monto, 0) as precio,
      (g.created_at < '2026-12-15' and g.deuda_id is null and g.monto > 0) as viejo
    from pagos g join yo on yo.cliente_id = g.cliente_id left join suscripciones sx on sx.id = g.suscripcion_id),
  pg as (
    select g.*, g.viejo and count(*) over w > 1 and not (min(g.precio) over w > 0 and abs(g.monto * count(*) over w - sum(g.precio) over w) <= 1000) as imp
    from pg0 g window w as (partition by g.viejo, g.fecha, g.cuenta_recaudo_id, g.monto))
  select coalesce(json_agg(json_build_object(
      'fecha', g.fecha, 'desde', g.cubre_desde, 'hasta', g.cubre_hasta, 'monto', g.monto,
      'imp', coalesce(g.imp, false),
      'cortesia', coalesce(lower(trim(r.nombre)) = 'cortesía', false),
      'deuda', g.deuda_id is not null,
      'plataforma', coalesce(pp.nombre, c.plataforma, cx.plataforma), 'color', coalesce(pp.color, c.color, cx.color),
      'plan', pl.nombre, 'plan_id', pl.id, 'junto', coalesce(pl.por_plan, false),
      'id', coalesce(c.cod || coalesce(s.perfil_id,''), g.pf))
    order by g.fecha desc, g.num desc), '[]'::json)
  from pg g
  left join deudas d on d.id = g.deuda_id
  left join suscripciones s on s.id = coalesce(g.suscripcion_id, d.suscripcion_id)
  left join cta c on c.id = s.cuenta_id
  left join planes pl on pl.id = coalesce(d.plan_id, s.plan_id)
  left join plataformas pp on pp.id = pl.plataforma_id
  left join cuentas_recaudo r on r.id = g.cuenta_recaudo_id
  left join lateral (select x.plataforma, x.color from cta x
    where s.id is null and g.pf is not null and upper(x.cod) like upper(left(g.pf,1)) || '%'
    order by upper(x.cod) = upper(g.pf) desc, upper(x.cod) = upper(regexp_replace(g.pf, '[A-Za-z]$', '')) desc limit 1) cx on true;
$$;
