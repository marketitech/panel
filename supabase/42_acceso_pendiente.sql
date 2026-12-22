-- 42: toda persona que entra a la app del equipo debe estar aprobada.
-- mi_acceso dice si puede entrar: 'ok' (dueño o aprobado), 'cliente' (portal) o 'pendiente'.
-- Si alguien se registró sin invitación, su solicitud queda "Por aprobar" en Configuración → Equipo, con el rol más limitado (Lector).
create or replace function public.mi_acceso() returns text
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); d uuid; m text;
begin
  if u is null then return null; end if;
  if exists (select 1 from portal_clientes where user_id = u) then return 'cliente'; end if;
  -- El dueño es el usuario más antiguo que tiene cuentas (la fecha de registro no se puede falsificar)
  select x.id into d from auth.users x where exists (select 1 from cuentas c where c.user_id = x.id) order by x.created_at limit 1;
  if d is null or d = u then return 'ok'; end if;   -- el dueño (o una instalación nueva, todavía sin datos)
  if exists (select 1 from equipo where user_id = u and owner_id = d and aceptado) then return 'ok'; end if;
  if not exists (select 1 from equipo where user_id = u and owner_id = d) then
    select email into m from auth.users where id = u and email_confirmed_at is not null;
    if m is not null then
      insert into equipo (owner_id, email, rol, aceptado, user_id) values (d, lower(m), 'lector', false, u) on conflict do nothing;
    end if;
  end if;
  return 'pendiente';
end; $$;
revoke execute on function public.mi_acceso() from public, anon;
grant execute on function public.mi_acceso() to authenticated;
