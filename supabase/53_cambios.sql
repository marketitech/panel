-- 53: Descargar solo lo que cambió. Antes la app volvía a bajar todas las tablas completas cada 2 minutos.
-- "cambios" guarda una sola fila por registro tocado (tabla + id) con el número de la última operación que lo creó, editó o borró.
-- La app pregunta "¿qué cambió desde la última vez?" y trae solo esas filas. No guarda datos de los registros, solo su id.
create table public.cambios(
  tabla text not null,
  id uuid not null,
  user_id uuid not null,
  tx xid8 not null,
  borrado boolean not null,
  primary key (tabla, id)
);
create index cambios_desde on public.cambios(user_id, tx);
alter table public.cambios enable row level security;
revoke all on public.cambios from anon, authenticated;
grant select on public.cambios to authenticated;
create policy cambios_ver on public.cambios for select to authenticated using (user_id = (select cuenta_id()));

create function public.cambios_guarda() returns trigger
language plpgsql security definer set search_path = public as $$
declare f jsonb; d uuid;
begin
  if tg_op = 'UPDATE' and new is not distinct from old then return null; end if;
  f := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  d := coalesce(f->>'owner_id', f->>'user_id')::uuid;
  if d is null then return null; end if;
  insert into cambios(tabla, id, user_id, tx, borrado)
  values (tg_table_name, (f->>'id')::uuid, d, pg_current_xact_id(), tg_op = 'DELETE')
  on conflict (tabla, id) do update set user_id = excluded.user_id, tx = excluded.tx, borrado = excluded.borrado;
  return null;
end $$;
revoke execute on function public.cambios_guarda() from public, anon, authenticated;

do $$ declare t text; begin
  foreach t in array array['clientes','suscripciones','pagos','gastos','deudas','cancelaciones','cuentas','plataformas','planes','medios_pago',
    'cuentas_recaudo','equipo','novedades','actividades','ofertas','cupones','oferta_tipos','empleados','horas_trabajadas','reubicaciones',
    'liberaciones','ajustes','borrados','portal_solicitudes','roles','revision_reglas','revisiones'] loop
    execute format('create trigger zz_cambios after insert or update or delete on public.%I for each row execute function cambios_guarda()', t);
  end loop;
end $$;

-- p_desde: el punto que devolvió la llamada anterior ("hasta"); vacío = solo pide el punto actual.
-- "hasta" es la operación más antigua que todavía no termina: así un cambio que se guarda tarde nunca se salta (a lo sumo se trae dos veces).
-- p_conteo: además devuelve cuántas filas tiene cada tabla, para que la app compruebe que no le falta ni le sobra ninguna.
create function public.cambios_desde(p_desde text default null, p_conteo boolean default false) returns jsonb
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
      'revision_reglas', (select count(*) from revision_reglas), 'revisiones', (select count(*) from revisiones)) end)
$$;
revoke execute on function public.cambios_desde(text, boolean) from public, anon;
grant execute on function public.cambios_desde(text, boolean) to authenticated;
