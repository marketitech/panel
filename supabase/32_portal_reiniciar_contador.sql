-- 32 · Reiniciar el contador de 30 días de "Pedir otra cuenta" (Utilidades/Suscripciones → Reubicar → Solicitudes del portal).
-- Las solicitudes reiniciadas ya no cuentan para el límite de 1 vez cada 30 días por plataforma (siguen en el historial).
alter table public.portal_solicitudes add column if not exists reiniciada_en timestamptz;
alter table public.portal_solicitudes add column if not exists reiniciada_por text;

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
  select * into u from portal_solicitudes where cliente_id = cli and plataforma = pf and reiniciada_en is null
    and created_at > now() - interval '30 days' order by created_at desc limit 1;
  if found then
    if u.sin_cupo and not u.reubicada then return json_build_object('estado','pendiente'); end if;
    return json_build_object('estado','reciente');
  end if;
  return json_build_object('estado','puede');
end; $$;
revoke execute on function portal_otra_info(uuid, uuid) from public, anon, authenticated;
