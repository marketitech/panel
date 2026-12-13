-- 12: las invitaciones ya no se aceptan solas; el administrador las aprueba.
-- Al registrarse, la persona invitada queda vinculada a la invitación pero sin acceso
-- hasta que un administrador pulse "Aprobar acceso" en Configuración → Equipo.
create or replace function public.vincular_invitacion() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update equipo set user_id = new.id where lower(email) = lower(new.email) and user_id is null;
  return new;
end; $$;

-- Si la persona ya tenía cuenta antes de ser invitada, se vincula al crear la invitación.
create or replace function public.vincular_usuario_existente() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.user_id is null then
    select id into new.user_id from auth.users where lower(email) = lower(new.email) limit 1;
  end if;
  new.aceptado := coalesce(new.aceptado, false) and new.user_id is not null;
  return new;
end; $$;
drop trigger if exists equipo_vincular on equipo;
create trigger equipo_vincular before insert on equipo for each row execute function public.vincular_usuario_existente();

-- Nadie puede quedar aprobado si todavía no se ha registrado.
create or replace function public.equipo_aprobar_valida() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.aceptado and new.user_id is null then
    raise exception 'La persona todavía no se ha registrado con ese correo.';
  end if;
  return new;
end; $$;
drop trigger if exists equipo_aprobar_valida on equipo;
create trigger equipo_aprobar_valida before update on equipo for each row execute function public.equipo_aprobar_valida();

revoke execute on function public.vincular_invitacion() from public, anon, authenticated;
revoke execute on function public.vincular_usuario_existente() from public, anon, authenticated;
revoke execute on function public.equipo_aprobar_valida() from public, anon, authenticated;
