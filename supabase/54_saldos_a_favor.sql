-- 54 · Saldos a favor: lo que el cliente pagó y no usó cuando cancela antes de que venza lo pagado.
-- Se crea al registrar la cancelación. Al crearlo, la suscripción termina en la fecha "corte" (su próximo cobro pasa a esa fecha) y "antes" guarda
-- la fecha que tenía, para devolverla si la cancelación se marca Recuperada o se elimina.
-- "usado" lo mueven los ingresos (pagos.saldo_usos); nunca puede pasar de "monto".
create table public.saldos(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default cuenta_id(),
  created_at timestamptz default now(),
  num bigint generated always as identity,
  cliente_id uuid not null references public.clientes(id) on delete restrict,
  cancelacion_id uuid references public.cancelaciones(id) on delete set null,
  suscripcion_id uuid references public.suscripciones(id) on delete set null,
  otras uuid[] not null default '{}',
  plan_id uuid references public.planes(id) on delete set null,
  corte date not null,
  dias integer not null check (dias > 0),
  monto numeric not null check (monto > 0),
  usado numeric not null default 0,
  anulado boolean not null default false,
  antes jsonb,
  por text default (auth.jwt() ->> 'email'),
  constraint saldos_usado check (usado >= 0 and usado <= monto),
  constraint saldos_vivo check (anulado or antes is not null)   -- el de una cancelación Recuperada queda Anulado y no se reactiva
);
create index saldos_cliente on public.saldos(cliente_id);
create index saldos_cancelacion on public.saldos(cancelacion_id);
create index saldos_suscripcion on public.saldos(suscripcion_id);
create index saldos_plan on public.saldos(plan_id);
create index saldos_user on public.saldos(user_id);
alter table public.saldos enable row level security;
revoke all on public.saldos from anon;
grant select on public.saldos to authenticated;
create policy "ver datos de mi cuenta" on public.saldos for select to authenticated using (user_id = (select cuenta_id()));
create policy "crear si no soy lector" on public.saldos for insert to authenticated with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
create policy "editar si no soy lector" on public.saldos for update to authenticated
  using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector') with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
revoke insert, update, delete, truncate on public.saldos from authenticated;
grant insert (cliente_id, cancelacion_id, suscripcion_id, otras, plan_id, corte, dias, monto) on public.saldos to authenticated;
grant update (anulado) on public.saldos to authenticated;   -- lo demás solo lo cambian las reglas de abajo

-- 1) Al crear el saldo: guarda las fechas de pago que había y termina la suscripción en la fecha de corte
create function public.saldos_corta() returns trigger language plpgsql security definer set search_path = public as $$
declare ids uuid[] := array_remove(new.suscripcion_id || new.otras, null);
begin
  if not exists (select 1 from clientes where id = new.cliente_id and user_id = new.user_id)
     or not exists (select 1 from cancelaciones where id = new.cancelacion_id and user_id = new.user_id and cliente_id = new.cliente_id and estado = 'por cancelar')
  then raise exception 'El saldo a favor necesita una cancelación pendiente de ese cliente.'; end if;
  if (select count(*) from suscripciones where id = any(ids) and user_id = new.user_id and cliente_id = new.cliente_id and proximo_cobro > new.corte) = 0
  then raise exception 'La suscripción no tiene días pagados después del %.', to_char(new.corte, 'DD/MM/YY'); end if;
  if exists (select 1 from saldos where cancelacion_id = new.cancelacion_id) then raise exception 'Esta cancelación ya tiene un saldo a favor.'; end if;
  select jsonb_object_agg(id, proximo_cobro) into new.antes from suscripciones
   where id = any(ids) and user_id = new.user_id and cliente_id = new.cliente_id and proximo_cobro > new.corte;
  update suscripciones set proximo_cobro = new.corte where id in (select k::uuid from jsonb_object_keys(new.antes) k);
  new.usado := 0; new.anulado := false;
  return new;
end $$;
create trigger saldos_corta before insert on public.saldos for each row execute function public.saldos_corta();

-- 2) Cancelación Recuperada o eliminada: el saldo se anula y las suscripciones recuperan su fecha de pago. Si ya se usó, no se permite.
create function public.saldos_devuelve() returns trigger language plpgsql security definer set search_path = public as $$
declare s record;
begin
  for s in select * from saldos where cancelacion_id = old.id and user_id = old.user_id and antes is not null for update loop
    if tg_op = 'UPDATE' and new.estado is distinct from 'recuperada' then
      if new.suscripcion_id is not null and new.suscripcion_id is distinct from old.suscripcion_id and not s.anulado then
        raise exception 'Esta cancelación dejó el saldo a favor F%: no se puede pasar a otra suscripción. Márcala Recuperada y registra una nueva.', lpad(s.num::text, 4, '0'); end if;
      continue;
    end if;
    if s.usado > 0 then raise exception 'El cliente ya usó el saldo a favor F% de esta cancelación. Para recuperarla, primero elimina el ingreso donde lo usó.', lpad(s.num::text, 4, '0'); end if;
    update suscripciones x set proximo_cobro = (s.antes->>(x.id::text))::date, estado = case when x.estado = 'por cancelar' then 'activa' else x.estado end
     where s.antes ? x.id::text and x.user_id = s.user_id and x.cliente_id = s.cliente_id and x.proximo_cobro = s.corte;
    update saldos set anulado = true, antes = null where id = s.id;
  end loop;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger saldos_devuelve before update of estado, suscripcion_id or delete on public.cancelaciones for each row execute function public.saldos_devuelve();

-- 3) Ingresos pagados con saldo. monto = el dinero que entró; saldo = lo que se cubrió con saldo a favor; saldo_usos = de cuáles saldos salió {id: valor}.
alter table public.pagos add column saldo numeric not null default 0, add column saldo_usos jsonb;
create function public.pagos_saldo_suma() returns trigger language plpgsql set search_path = public as $$
begin
  if new.saldo_usos = '{}'::jsonb or new.saldo_usos = 'null'::jsonb then new.saldo_usos := null; end if;
  if exists (select 1 from jsonb_each_text(new.saldo_usos) where value::numeric <= 0) then raise exception 'El saldo usado debe ser mayor que $ 0.'; end if;
  new.saldo := coalesce((select sum(value::numeric) from jsonb_each_text(new.saldo_usos)), 0);
  return new;
end $$;
create trigger pagos_saldo_suma before insert or update of saldo, saldo_usos on public.pagos for each row execute function public.pagos_saldo_suma();

create function public.pagos_saldo_sync() returns trigger language plpgsql security definer set search_path = public as $$
declare u record;
begin
  if tg_op in ('UPDATE','DELETE') then
    for u in select key::uuid id, value::numeric v from jsonb_each_text(old.saldo_usos) order by key loop
      update saldos set usado = greatest(0, usado - u.v) where id = u.id and user_id = old.user_id;
    end loop;
  end if;
  if tg_op in ('INSERT','UPDATE') then
    for u in select key::uuid id, value::numeric v from jsonb_each_text(new.saldo_usos) order by key loop
      update saldos set usado = usado + u.v where id = u.id and user_id = new.user_id and not anulado and usado + u.v <= monto;
      if not found then raise exception 'El saldo a favor ya no alcanza o se anuló. Vuelve a abrir el ingreso para ver lo disponible.'; end if;
    end loop;
  end if;
  return null;
end $$;
create trigger pagos_saldo_sync after insert or delete or update of saldo_usos on public.pagos for each row execute function public.pagos_saldo_sync();

-- 4) Una deuda también se puede pagar con saldo a favor: cuenta el dinero más el saldo
create or replace function public.pagos_deuda_sync() returns trigger language plpgsql security definer set search_path = public as $$
declare a numeric := 0; n numeric := 0;
begin
  if tg_op in ('UPDATE','DELETE') then a := coalesce(old.monto,0) + coalesce(old.saldo,0); end if;
  if tg_op in ('INSERT','UPDATE') then n := coalesce(new.monto,0) + coalesce(new.saldo,0); end if;
  if tg_op in ('UPDATE','DELETE') and old.deuda_id is not null then
    update deudas set abonado = greatest(0, coalesce(abonado,0) - a),
      estado = case when estado = 'expirada' then estado when coalesce(monto,0) > 0 and greatest(0, coalesce(abonado,0) - a) >= monto then 'pagada' else 'en mora' end
     where id = old.deuda_id;
  end if;
  if tg_op in ('INSERT','UPDATE') and new.deuda_id is not null then
    update deudas set abonado = coalesce(abonado,0) + n,
      estado = case when estado = 'expirada' then estado when coalesce(abonado,0) + n >= coalesce(monto,0) then 'pagada' else estado end
     where id = new.deuda_id;
  end if;
  return coalesce(new, old);
end $$;
drop trigger pagos_deuda_sync on public.pagos;
create trigger pagos_deuda_sync after insert or delete or update of monto, deuda_id, saldo_usos on public.pagos for each row execute function public.pagos_deuda_sync();

revoke execute on function public.saldos_corta(), public.saldos_devuelve(), public.pagos_saldo_suma(), public.pagos_saldo_sync(), public.pagos_deuda_sync() from public, anon, authenticated;

-- 5) Cambios en vivo, historial y descarga de solo lo que cambió
create trigger zz_cambios after insert or update or delete on public.saldos for each row execute function cambios_guarda();
create trigger zz_historial after insert or update or delete on public.saldos for each row execute function historial_guarda();
alter publication supabase_realtime add table public.saldos;
create or replace function public.cambios_desde(p_desde text default null, p_conteo boolean default false) returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'dueno', (select cuenta_id()),
    'hasta', pg_snapshot_xmin(pg_current_snapshot())::text,
    'cambios', case when p_desde is null then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('t', g.tabla, 'i', g.i, 'b', g.b)) from (
        select c.tabla, coalesce(jsonb_agg(c.id) filter (where not c.borrado), '[]') i, coalesce(jsonb_agg(c.id) filter (where c.borrado), '[]') b
        from cambios c
        where c.user_id = (select cuenta_id()) and c.tx >= p_desde::xid8 and c.tx < pg_snapshot_xmax(pg_current_snapshot())
        group by c.tabla) g), '[]'::jsonb) end,
    'conteo', case when p_conteo then jsonb_build_object(
      'clientes', (select count(*) from clientes), 'suscripciones', (select count(*) from suscripciones), 'pagos', (select count(*) from pagos),
      'gastos', (select count(*) from gastos), 'deudas', (select count(*) from deudas), 'cancelaciones', (select count(*) from cancelaciones),
      'cuentas', (select count(*) from cuentas), 'plataformas', (select count(*) from plataformas), 'planes', (select count(*) from planes),
      'medios_pago', (select count(*) from medios_pago), 'cuentas_recaudo', (select count(*) from cuentas_recaudo), 'equipo', (select count(*) from equipo),
      'novedades', (select count(*) from novedades), 'actividades', (select count(*) from actividades), 'ofertas', (select count(*) from ofertas),
      'cupones', (select count(*) from cupones), 'oferta_tipos', (select count(*) from oferta_tipos), 'empleados', (select count(*) from empleados),
      'horas_trabajadas', (select count(*) from horas_trabajadas), 'reubicaciones', (select count(*) from reubicaciones),
      'liberaciones', (select count(*) from liberaciones), 'ajustes', (select count(*) from ajustes), 'borrados', (select count(*) from borrados),
      'portal_solicitudes', (select count(*) from portal_solicitudes), 'roles', (select count(*) from roles),
      'revision_reglas', (select count(*) from revision_reglas), 'revisiones', (select count(*) from revisiones), 'saldos', (select count(*) from saldos)) end)
$$;

-- 6) Portal, Historial de pagos: muestra lo que valió cada pago, contando lo que se cubrió con saldo a favor
do $$ declare d text := pg_get_functiondef('public.portal_pagos()'::regprocedure); begin
  if position('''monto'', g.monto,' in d) = 0 then raise exception 'portal_pagos cambió: revisa el reemplazo'; end if;
  execute replace(d, '''monto'', g.monto,', '''monto'', g.monto + g.saldo,');
end $$;
