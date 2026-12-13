-- Ejecutar UNA vez en Supabase > SQL Editor (después de 02, 03 y 04).
create table equipo (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  user_id uuid references auth.users on delete set null,
  email text not null,
  rol text not null default 'editor' check (rol in ('admin','editor','lector')),
  invitado_en timestamptz default now(),
  aceptado boolean not null default false,
  unique (owner_id, email)
);
alter table equipo add constraint equipo_owner_id_fkey foreign key (owner_id) references auth.users on delete cascade;

-- Cuenta a la que pertenecen los datos de quien está autenticado: su propio id,
-- o el del dueño de la cuenta a la que fue invitado y ya aceptó.
create or replace function cuenta_id() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select owner_id from equipo where user_id = auth.uid() and aceptado = true limit 1), auth.uid());
$$;

-- Rol de quien está autenticado dentro de esa cuenta.
create or replace function mi_rol() returns text
language sql stable security definer set search_path = public as $$
  select case when auth.uid() = cuenta_id() then 'admin'
    else coalesce((select rol from equipo where user_id = auth.uid() and aceptado = true limit 1), 'lector') end;
$$;

alter table equipo alter column owner_id set default cuenta_id();
alter table equipo enable row level security;
create policy "ver mi equipo" on equipo for select using (owner_id = cuenta_id());
create policy "admin gestiona equipo" on equipo for insert with check (owner_id = cuenta_id() and mi_rol() = 'admin');
create policy "admin edita equipo" on equipo for update using (owner_id = cuenta_id() and mi_rol() = 'admin') with check (owner_id = cuenta_id() and mi_rol() = 'admin');
create policy "admin elimina equipo" on equipo for delete using (owner_id = cuenta_id() and mi_rol() = 'admin');

-- Vincula automáticamente a un invitado cuando crea su cuenta con el correo invitado.
create or replace function vincular_invitacion() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update equipo set user_id = new.id, aceptado = true where email = new.email and aceptado = false;
  return new;
end;
$$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function vincular_invitacion();

-- Todas las tablas de datos pasan de "solo mis filas" a "las de mi cuenta", con permisos por rol.
do $$ declare t text; begin
  foreach t in array array['clientes','suscripciones','pagos','gastos','deudas','retiros','cuentas','plataformas','planes','medios_pago','empleados','horas_trabajadas'] loop
    execute format('drop policy if exists "solo mis datos" on %I', t);
    execute format('alter table %I alter column user_id set default cuenta_id()', t);
    execute format('create policy "ver datos de mi cuenta" on %I for select using (user_id = cuenta_id())', t);
    execute format('create policy "crear si no soy lector" on %I for insert with check (user_id = cuenta_id() and mi_rol() <> ''lector'')', t);
    execute format('create policy "editar si no soy lector" on %I for update using (user_id = cuenta_id() and mi_rol() <> ''lector'') with check (user_id = cuenta_id() and mi_rol() <> ''lector'')', t);
    execute format('create policy "eliminar si no soy lector" on %I for delete using (user_id = cuenta_id() and mi_rol() <> ''lector'')', t);
  end loop;
end $$;
