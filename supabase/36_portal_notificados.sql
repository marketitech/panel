-- 36 · Portal de clientes: columna Notificados.
-- Al copiar el mensaje de bienvenida (Copiar mensaje o Restablecer) el cliente queda marcado como notificado, con la fecha y quién lo copió.
alter table public.portal_clientes add column if not exists notificado_en timestamptz;
alter table public.portal_clientes add column if not exists notificado_por text;

create or replace function portal_notificado(cid uuid) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare t timestamptz := now();
begin
  if cuenta_id() is null then raise exception 'Sin permiso.'; end if;
  update portal_clientes set notificado_en = t, notificado_por = coalesce(auth.jwt()->>'email', '')
    where cliente_id = cid and owner_id = cuenta_id();
  if not found then raise exception 'Este cliente no tiene acceso al portal.'; end if;
  return t;
end; $$;
revoke execute on function portal_notificado(uuid) from public, anon;
grant execute on function portal_notificado(uuid) to authenticated;
