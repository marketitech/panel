-- Carga más rápida: las reglas de seguridad (RLS) calculaban cuenta_id() y mi_rol() una vez por cada fila.
-- Envolverlas en (select ...) hace que se calculen una sola vez por consulta. Mismas reglas, mismo resultado.
do $$
declare p record; q text; c text; s text;
begin
  for p in select tablename, policyname, qual, with_check from pg_policies where schemaname = 'public'
      and coalesce(qual,'') || coalesce(with_check,'') not ilike '%select cuenta_id%'
      and coalesce(qual,'') || coalesce(with_check,'') not ilike '%select mi_rol%' loop
    q := p.qual; c := p.with_check;
    if q is not null then
      q := replace(replace(q, 'cuenta_id()', '(select cuenta_id())'), 'mi_rol()', '(select mi_rol())');
    end if;
    if c is not null then
      c := replace(replace(c, 'cuenta_id()', '(select cuenta_id())'), 'mi_rol()', '(select mi_rol())');
    end if;
    if q is distinct from p.qual or c is distinct from p.with_check then
      s := format('alter policy %I on public.%I', p.policyname, p.tablename);
      if q is not null then s := s || ' using (' || q || ')'; end if;
      if c is not null then s := s || ' with check (' || c || ')'; end if;
      execute s;
    end if;
  end loop;
end $$;

-- Índices para leer las tablas grandes ya ordenadas, sin ordenarlas completas en cada página.
create index if not exists pagos_carga on public.pagos (user_id, created_at desc, id);
create index if not exists clientes_carga on public.clientes (user_id, created_at desc, id);
create index if not exists suscripciones_carga on public.suscripciones (user_id, created_at desc, id);
create index if not exists cuentas_carga on public.cuentas (user_id, created_at desc, id);
