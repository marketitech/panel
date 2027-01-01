-- 60 · Encuesta de salida con cupón.
-- Al cancelar su última suscripción (sin deudas), el cliente recibe un enlace propio a una encuesta corta. Al terminarla se crea su cupón.
-- ofertas.encuesta: null = la oferta no es de encuesta. {meses:6} = máximo un cupón por cliente cada 6 meses. ofertas.mensaje es el texto que acompaña el enlace.
alter table public.ofertas add column if not exists encuesta jsonb;

create function public.encuesta_token() returns text language sql volatile set search_path = public, extensions as $$
  select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + get_byte(b, i) % 32, 1), '') from (select gen_random_bytes(12) b) x, generate_series(0, 11) i $$;

create table public.encuestas(
  id uuid primary key default gen_random_uuid(), user_id uuid not null default cuenta_id(), created_at timestamptz not null default now(),
  token text not null unique default encuesta_token(),
  oferta_id uuid not null references public.ofertas(id) on delete cascade,
  cliente_id uuid not null references public.clientes(id) on delete cascade,
  cancelacion_id uuid not null unique references public.cancelaciones(id) on delete cascade,
  respondida_en timestamptz, experiencia smallint check (experiencia between 1 and 5), volver text, mejorar text,
  cupon_id uuid references public.cupones(id) on delete set null);
create index encuestas_cliente on public.encuestas(cliente_id);
create index encuestas_oferta on public.encuestas(oferta_id);
create index encuestas_cupon on public.encuestas(cupon_id);
alter table public.encuestas enable row level security;
revoke all on public.encuestas from anon, authenticated;
-- El equipo crea el enlace y lee las respuestas; nadie las edita a mano
grant select, insert on public.encuestas to authenticated;
create policy "ver datos de mi cuenta" on public.encuestas for select to authenticated using (user_id = (select cuenta_id()));
create policy "crear si no soy lector" on public.encuestas for insert to authenticated with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector'
  and respondida_en is null and cupon_id is null
  and exists (select 1 from ofertas o where o.id = oferta_id and o.user_id = encuestas.user_id and o.encuesta is not null)
  and exists (select 1 from cancelaciones c where c.id = cancelacion_id and c.user_id = encuestas.user_id and c.cliente_id = encuestas.cliente_id));
create trigger zz_cambios after insert or update or delete on public.encuestas for each row execute function cambios_guarda();
alter publication supabase_realtime add table public.encuestas;

-- Lo que ve la página de la encuesta. Solo sale el primer nombre y el cupón de ese enlace.
-- estado: lista (se puede responder) · respondida (trae el cupón) · cerrada · null si el enlace no existe
create function public.encuesta_ver(t text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e encuestas; o ofertas; c cupones; r cancelaciones; hoy date := (now() at time zone 'America/Bogota')::date; ab boolean;
begin
  select * into e from encuestas where token = upper(t);
  if not found then return null; end if;
  select * into o from ofertas where id = e.oferta_id;
  select * into r from cancelaciones where id = e.cancelacion_id;
  if e.respondida_en is not null then select * into c from cupones where id = e.cupon_id; end if;
  ab := o.encuesta is not null and o.estado = 'activa' and (o.desde is null or hoy >= o.desde) and (o.hasta is null or hoy <= o.hasta) and r.estado <> 'recuperada'
    and (o.cupo is null or (select count(*) from cupones x where x.oferta_id = o.id and x.estado <> 'anulado') < o.cupo)
    and not exists (select 1 from encuestas x where x.cliente_id = e.cliente_id and x.id <> e.id and x.cupon_id is not null
      and x.respondida_en > now() - make_interval(months => coalesce((o.encuesta->>'meses')::int, 6)));
  return jsonb_build_object(
    'estado', case when e.respondida_en is not null then 'respondida' when ab then 'lista' else 'cerrada' end,
    'nombre', coalesce((select initcap(split_part(trim(nombre), ' ', 1)) from clientes where id = e.cliente_id), ''),
    'cupon', case when c.id is not null then jsonb_build_object('codigo', c.codigo,
      'estado', case when c.estado = 'disponible' and c.vence < hoy then 'vencido' else c.estado end, 'vence', least(c.vence, o.hasta),
      'tipo', o.beneficio_tipo, 'beneficio', o.beneficio, 'detalle', o.detalle, 'uso', o.uso,
      'plataformas', (select jsonb_agg(p.nombre order by p.nombre) from plataformas p where p.id = any(o.canje_plataformas))) end);
end $$;

-- Guarda las respuestas y crea el cupón. Responder dos veces devuelve el mismo cupón.
create function public.encuesta_enviar(t text, p_experiencia int, p_volver text, p_mejorar text default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare e encuestas; o ofertas; cid uuid; hoy date := (now() at time zone 'America/Bogota')::date; cod text;
begin
  select * into e from encuestas where token = upper(t);
  if not found then return null; end if;
  perform 1 from clientes where id = e.cliente_id for update;   -- una respuesta a la vez por cliente
  select * into e from encuestas where id = e.id for update;
  if encuesta_ver(t)->>'estado' <> 'lista' then return encuesta_ver(t); end if;
  if p_experiencia is null or p_experiencia not between 1 and 5 or coalesce(trim(p_volver), '') = '' then raise exception 'Faltan respuestas'; end if;
  select * into o from ofertas where id = e.oferta_id;
  for i in 1..8 loop
    cod := upper(o.cupon) || '-' || left(encuesta_token(), 4);
    begin
      insert into cupones(user_id, oferta_id, cliente_id, cancelacion_id, codigo, vence)
      values (e.user_id, o.id, e.cliente_id, e.cancelacion_id, cod, hoy + o.vigencia_dias) returning id into cid;
      exit;
    exception when unique_violation then cid := null; end;
  end loop;
  if cid is null then raise exception 'No se pudo crear el cupón'; end if;
  update encuestas set respondida_en = now(), experiencia = p_experiencia, volver = left(trim(p_volver), 80),
    mejorar = nullif(left(trim(coalesce(p_mejorar, '')), 600), ''), cupon_id = cid where id = e.id;
  -- Un cupón a la vez: el automático de esa misma cancelación, si ya existía sin usar, se anula
  update cupones set estado = 'anulado' where cancelacion_id = e.cancelacion_id and id <> cid and estado = 'disponible';
  return encuesta_ver(t);
end $$;
revoke execute on function public.encuesta_token() from public, anon;
grant execute on function public.encuesta_token() to authenticated;
revoke execute on function public.encuesta_ver(text), public.encuesta_enviar(text, int, text, text) from public;
grant execute on function public.encuesta_ver(text), public.encuesta_enviar(text, int, text, text) to anon, authenticated;

-- Si la cancelación se recupera o se elimina, el cupón de su encuesta se anula (si no lo ha usado)
create function public.encuesta_anula() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' or (new.estado = 'recuperada' and old.estado is distinct from 'recuperada') then
    update cupones set estado = 'anulado' where estado = 'disponible' and id in (select cupon_id from encuestas where cancelacion_id = old.id);
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke execute on function public.encuesta_anula() from public, anon, authenticated;
create trigger encuesta_anula before delete or update of estado on public.cancelaciones for each row execute function public.encuesta_anula();

-- La app comprueba que no le falte ninguna encuesta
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
      'revision_reglas', (select count(*) from revision_reglas), 'revisiones', (select count(*) from revisiones), 'saldos', (select count(*) from saldos),
      'codigos', (select count(*) from codigos), 'encuestas', (select count(*) from encuestas)) end)
$$;
