-- 60 · Códigos de Disney+ y HBO: los ven todos los clientes de la cuenta mientras no venzan, sin pedirlos en el Portal.
-- Netflix va por perfil. Los planes con Ocultar datos no ven ninguno.
-- codigos_esperas y portal_codigo_espera ya no se usan; se dejan para las páginas del Portal que sigan abiertas con la versión anterior.
create or replace function public.codigos_de(cli uuid) returns table(id uuid, sid uuid)
language sql stable security definer set search_path = public as $$
  select c.id, s.id from codigos c
    join suscripciones s on s.cliente_id = cli and s.estado in ('activa','gratis')
      and (c.suscripcion_id = s.id or (c.tipo = 'codigo' and c.cuenta_id = s.cuenta_id))
    left join planes pl on pl.id = s.plan_id
  where not c.solo_equipo and c.vence_en > now() and not coalesce(pl.portal_oculto, false);
$$;
