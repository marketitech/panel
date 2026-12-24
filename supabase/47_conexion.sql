-- 47: Conexión. Mide cuánto tiempo usa la app cada persona del equipo (Rendimiento → Conexión).
-- La app avisa una vez por minuto si está en uso o abierta sin uso; aquí se guardan tramos (desde, hasta), con la hora del servidor.
-- No se guarda qué escribe ni qué mira la persona. Solo el dueño puede leer los tramos y nadie puede editarlos desde la app.
create table public.conexion(
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users on delete cascade,
  persona uuid not null references auth.users on delete cascade,
  por text not null,
  ini timestamptz not null default now(),
  fin timestamptz not null default now(),
  uso boolean not null
);
create index conexion_rango on public.conexion(user_id, ini);
create index conexion_ultimo on public.conexion(persona, fin desc);
alter table public.conexion enable row level security;
revoke all on public.conexion from anon, authenticated;
grant select on public.conexion to authenticated;
create policy conexion_ver on public.conexion for select to authenticated using (user_id = (select auth.uid()));

create function public.conexion_marca(p_uso boolean) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid := auth.uid(); d uuid := cuenta_id(); m text; r conexion; t timestamptz := clock_timestamp();
begin
  if u is null or d is null or p_uso is null then return; end if;
  perform pg_advisory_xact_lock(hashtext('conexion'), hashtext(u::text));
  select lower(email) into m from auth.users where id = u;
  if m is null then return; end if;
  select * into r from conexion where persona = u order by fin desc, id desc limit 1;
  if r.id is not null and t - r.fin <= interval '150 seconds' then
    if r.uso = p_uso then update conexion set fin = t where id = r.id; return; end if;
    -- Otra ventana o equipo de la misma persona está en uso: vale el uso
    if r.uso and not p_uso and t - r.fin < interval '90 seconds' then return; end if;
    insert into conexion(user_id, persona, por, ini, fin, uso) values (d, u, m, r.fin, t, p_uso);
  else
    insert into conexion(user_id, persona, por, ini, fin, uso) values (d, u, m, t, t, p_uso);
  end if;
end $$;
revoke execute on function public.conexion_marca(boolean) from public, anon;
grant execute on function public.conexion_marca(boolean) to authenticated;

-- Cambios guardados por persona y día (hora de Colombia): cuántos, el primero y el último
create function public.conexion_cambios(p_desde date, p_hasta date)
returns table(por text, dia date, n bigint, primero timestamptz, ultimo timestamptz)
language sql stable security invoker set search_path = public as $$
  select lower(x.por), (x.t at time zone 'America/Bogota')::date, count(*), min(x.t), max(x.t)
  from (
    select h.por, h.creado_en t from historial h
     where h.creado_en >= p_desde::timestamp at time zone 'America/Bogota' and h.creado_en < p_hasta::timestamp at time zone 'America/Bogota'
    union all
    select g.por, g.created_at from registro g
     where g.tipo = 'cobro' and g.created_at >= p_desde::timestamp at time zone 'America/Bogota' and g.created_at < p_hasta::timestamp at time zone 'America/Bogota'
  ) x
  where x.por is not null and (select auth.uid()) = (select cuenta_id())
  group by 1, 2
$$;
revoke execute on function public.conexion_cambios(date, date) from public, anon;
grant execute on function public.conexion_cambios(date, date) to authenticated;
