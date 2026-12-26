-- 50 · Historial de pagos en el portal de clientes (pestaña Pagos).
-- Cada cliente ve solo sus pagos: fecha, plataforma, plan, perfil, periodo y valor. No se envían datos internos
-- (nota, ajuste, cuenta de destino). Los ingresos importados sin suscripción conectada guardan su perfil en la nota
-- ("Perfil N123A"): de ahí se saca solo el ID, y la plataforma se toma de la cuenta con ese ID
-- (imp = importado del Excel: si pagó varias suscripciones a la vez, cada fila repite el valor total del comprobante)
-- o, si esa cuenta ya no existe, de las cuentas con la misma letra inicial.
create or replace function public.portal_pagos() returns json
language sql stable security definer set search_path = public as $$
  with yo as (select cliente_id from portal_clientes where user_id = auth.uid()),
  cta as (
    select a.id, p.nombre as plataforma, p.color,
      coalesce(a.codigo, upper(left(p.nombre,1)) || coalesce(substring(split_part(a.email,'@',1) from '\d+'), a.num::text)) as cod
    from cuentas a left join planes pl on pl.id = a.plan_id left join plataformas p on p.id = coalesce(a.plataforma_id, pl.plataforma_id)),
  pg as (
    select g.*, substring(g.nota from '^Perfil ([A-Za-z]+[0-9]+[A-Za-z]?)') as pf
    from pagos g join yo on yo.cliente_id = g.cliente_id)
  select coalesce(json_agg(json_build_object(
      'fecha', g.fecha, 'desde', g.cubre_desde, 'hasta', g.cubre_hasta, 'monto', g.monto,
      'imp', g.created_at < '2026-12-15',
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
revoke all on function public.portal_pagos() from public, anon;
grant execute on function public.portal_pagos() to authenticated;
