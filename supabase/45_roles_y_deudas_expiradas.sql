-- 45: roles del equipo con permisos y deudas Expiradas.
-- Cada persona del equipo tiene un rol (rol_id). Admin, Editor y Lector son fijos; los demás los crea un administrador en Configuración → Equipo.
-- equipo.rol (admin, editor o lector) se conserva y se llena solo desde el rol elegido: de él dependen las reglas de acceso de todas las tablas.
-- Permisos: editar, deudas_expirar, equipo, portal y vistas. El rol Admin siempre los tiene todos.

-- 1) Roles
create table public.roles(
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default public.cuenta_id() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  nombre text not null check (length(btrim(nombre)) between 1 and 40),
  base text not null default 'lector' check (base in ('admin','editor','lector')),
  permisos text[] not null default '{}' check (permisos <@ array['editar','deudas_expirar','equipo','portal','vistas']),
  sistema boolean not null default false
);
create unique index roles_nombre on public.roles(owner_id, lower(btrim(nombre)));
alter table public.roles enable row level security;
revoke all on public.roles from anon;
create policy "ver roles" on public.roles for select to authenticated using (owner_id = (select public.cuenta_id()));
create policy "admin crea roles" on public.roles for insert to authenticated with check (owner_id = (select public.cuenta_id()) and (select public.mi_rol()) = 'admin' and not sistema);
create policy "admin edita roles" on public.roles for update to authenticated using (owner_id = (select public.cuenta_id()) and (select public.mi_rol()) = 'admin' and not sistema) with check (owner_id = (select public.cuenta_id()) and not sistema);
create policy "admin elimina roles" on public.roles for delete to authenticated using (owner_id = (select public.cuenta_id()) and (select public.mi_rol()) = 'admin' and not sistema);

insert into public.roles(owner_id, nombre, base, permisos, sistema)
select o, n, b, p, true
  from (select distinct user_id o from public.cuentas union select distinct owner_id from public.equipo) d,
       (values ('Admin','admin',array['editar','deudas_expirar','equipo','portal','vistas']), ('Editor','editor',array['editar']), ('Lector','lector','{}'::text[])) v(n,b,p);

-- Un rol creado por el administrador es de edición o de solo lectura. Sin "editar", los demás permisos no aplican.
create function public.roles_base() returns trigger language plpgsql set search_path = public as $$
begin
  new.nombre := btrim(new.nombre);
  if not new.sistema then
    if 'editar' = any(new.permisos) then new.base := 'editor'; else new.base := 'lector'; new.permisos := '{}'; end if;
  end if;
  return new;
end $$;
create trigger roles_base before insert or update on public.roles for each row execute function public.roles_base();

-- 2) Cada persona con su rol
alter table public.equipo add column rol_id uuid references public.roles(id) on delete restrict;
update public.equipo e set rol_id = r.id from public.roles r where r.owner_id = e.owner_id and r.sistema and r.base = e.rol;
create index equipo_rol_id on public.equipo(rol_id);

-- Mantiene de acuerdo rol y rol_id. Si solo cambia rol (solicitudes sin invitación), se busca el rol fijo equivalente.
create function public.equipo_rol() returns trigger language plpgsql security definer set search_path = public as $$
declare b text;
begin
  if new.rol_id is null or (tg_op = 'UPDATE' and new.rol_id is not distinct from old.rol_id and new.rol is distinct from old.rol
       and new.rol is distinct from (select base from roles where id = new.rol_id)) then
    select id into new.rol_id from roles where owner_id = new.owner_id and sistema and base = new.rol;
  end if;
  if new.rol_id is not null then
    select base into b from roles where id = new.rol_id and owner_id = new.owner_id;
    if b is null then raise exception 'Ese rol no existe.'; end if;
    new.rol := b;
  end if;
  return new;
end $$;
create trigger equipo_rol before insert or update on public.equipo for each row execute function public.equipo_rol();

create function public.roles_a_equipo() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update equipo set rol = new.base where rol_id = new.id and rol <> new.base;
  return null;
end $$;
create trigger roles_a_equipo after update of base, permisos on public.roles for each row execute function public.roles_a_equipo();

-- 3) ¿La persona que está usando la app tiene este permiso?
create function public.puede(p text) returns boolean language sql stable security definer set search_path = public as $$
  select case mi_rol() when 'admin' then true when 'cliente' then false
    else exists (select 1 from equipo e join roles r on r.id = e.rol_id where e.user_id = auth.uid() and e.aceptado and p = any(r.permisos)) end;
$$;

-- 4) Equipo: lo gestiona quien tenga ese permiso, pero sin poder darse (ni dar) más permisos de los que tiene.
alter policy "admin gestiona equipo" on public.equipo with check (owner_id = (select public.cuenta_id()) and (select public.puede('equipo')));
alter policy "admin edita equipo" on public.equipo using (owner_id = (select public.cuenta_id()) and (select public.puede('equipo'))) with check (owner_id = (select public.cuenta_id()) and (select public.puede('equipo')));
alter policy "admin elimina equipo" on public.equipo using (owner_id = (select public.cuenta_id()) and (select public.puede('equipo')));

create function public.equipo_z_limite() returns trigger language plpgsql security definer set search_path = public as $$
declare mios text[]; r uuid;
begin
  if auth.uid() is not null and mi_rol() <> 'admin' then
    if (tg_op <> 'INSERT' and old.user_id = auth.uid()) or (tg_op <> 'DELETE' and new.user_id = auth.uid()) then
      raise exception 'No puedes cambiar tu propio rol ni tu acceso: pídeselo a un administrador.';
    end if;
    select ro.permisos into mios from equipo e join roles ro on ro.id = e.rol_id where e.user_id = auth.uid() and e.aceptado limit 1;
    foreach r in array array[case when tg_op <> 'INSERT' then old.rol_id end, case when tg_op <> 'DELETE' then new.rol_id end] loop
      if r is not null and exists (select 1 from roles where id = r and (base = 'admin' or not permisos <@ coalesce(mios,'{}'))) then
        raise exception 'Solo un administrador puede gestionar a alguien con más permisos que tú.';
      end if;
    end loop;
  end if;
  return coalesce(new, old);
end $$;
create trigger equipo_z_limite before insert or update or delete on public.equipo for each row execute function public.equipo_z_limite();

-- 5) Portal y vistas del equipo: antes solo Admin; ahora también los roles con ese permiso.
do $$ declare f text; d text; begin
  foreach f in array array['portal_crear_accesos(uuid[])','portal_quitar(uuid)','portal_restablecer(uuid)'] loop
    d := pg_get_functiondef(('public.' || f)::regprocedure);
    if position('if mi_rol() <> ''admin'' then' in d) = 0 then raise exception 'No se encontró la regla en %', f; end if;
    d := replace(replace(d, 'if mi_rol() <> ''admin'' then', 'if not puede(''portal'') then'), 'Solo un administrador puede', 'Tu rol no tiene permiso para');
    execute d;
  end loop;
end $$;
alter policy "admin gestiona vistas del equipo" on public.vistas_equipo using (user_id = (select public.cuenta_id()) and (select public.puede('vistas'))) with check (user_id = (select public.cuenta_id()) and (select public.puede('vistas')));

-- 6) Deudas: estado Expirada (ya no se cobra). Solo la pone o la quita quien tenga el permiso.
do $$ declare c text; begin
  for c in select conname from pg_constraint where conrelid = 'public.deudas'::regclass and contype = 'c' and pg_get_constraintdef(oid) ilike '%estado%' loop
    execute format('alter table public.deudas drop constraint %I', c);
  end loop;
end $$;
alter table public.deudas add constraint deudas_estado_check check (estado in ('en mora','pagada','expirada'));

create function public.deudas_expirar() returns trigger language plpgsql security definer set search_path = public as $$
declare antes boolean := false;
begin
  if tg_op = 'UPDATE' then antes := coalesce(old.estado,'') = 'expirada'; end if;
  if (coalesce(new.estado,'') = 'expirada') <> antes and auth.uid() is not null and not puede('deudas_expirar') then
    raise exception 'Tu rol no tiene permiso para marcar deudas como Expirada ni para quitarles ese estado.';
  end if;
  return new;
end $$;
create trigger deudas_expirar before insert or update on public.deudas for each row execute function public.deudas_expirar();

-- Los ingresos que se corrigen o se borran cambian el Abonado de una deuda Expirada, pero no su estado.
create or replace function public.pagos_deuda_sync() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('UPDATE','DELETE') and old.deuda_id is not null then
    update deudas set abonado = greatest(0, coalesce(abonado,0) - coalesce(old.monto,0)),
      estado = case when estado = 'expirada' then estado when coalesce(monto,0) > 0 and greatest(0, coalesce(abonado,0) - coalesce(old.monto,0)) >= monto then 'pagada' else 'en mora' end
     where id = old.deuda_id;
  end if;
  if tg_op in ('INSERT','UPDATE') and new.deuda_id is not null then
    update deudas set abonado = coalesce(abonado,0) + coalesce(new.monto,0),
      estado = case when estado = 'expirada' then estado when coalesce(abonado,0) + coalesce(new.monto,0) >= coalesce(monto,0) then 'pagada' else estado end
     where id = new.deuda_id;
  end if;
  return coalesce(new, old);
end $$;

-- 7) Historial y datos en vivo
create trigger zz_historial after insert or update or delete on public.roles for each row execute function public.historial_guarda();
alter publication supabase_realtime add table public.roles;

revoke execute on function public.puede(text) from public, anon;
grant execute on function public.puede(text) to authenticated;
revoke execute on function public.roles_base(), public.equipo_rol(), public.roles_a_equipo(), public.equipo_z_limite(), public.deudas_expirar() from public, anon, authenticated;
