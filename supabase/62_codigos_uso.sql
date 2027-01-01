-- 62 · Aviso al equipo cuando un cliente copia su código o abre su botón, y cuando Netflix confirma el hogar.
-- Netflix envía un correo "Confirmación: se ha confirmado tu hogar" a la cuenta. Saluda al perfil principal, no a quien lo pidió:
-- por eso se une con el último aviso de hogar de esa cuenta en los 20 minutos anteriores.
alter table public.codigos add column confirmado_en timestamptz;

create table public.codigos_usos(
  id uuid primary key default gen_random_uuid(), user_id uuid not null, created_at timestamptz not null default now(),
  codigo_id uuid not null references public.codigos(id) on delete cascade,
  suscripcion_id uuid not null references public.suscripciones(id) on delete cascade,
  accion text not null check (accion in ('copio','abrio')), unique(codigo_id, suscripcion_id, accion));
create index codigos_usos_sus on public.codigos_usos(suscripcion_id);
alter table public.codigos_usos enable row level security;
revoke all on public.codigos_usos from anon, authenticated;
grant select on public.codigos_usos to authenticated;
grant all on public.codigos_usos to service_role;
create policy "ver datos de mi cuenta" on public.codigos_usos for select to authenticated using (user_id = (select cuenta_id()));
create trigger zz_cambios after insert or update or delete on public.codigos_usos for each row execute function cambios_guarda();
alter publication supabase_realtime add table public.codigos_usos;

-- El Portal avisa qué hizo el cliente; solo vale para los códigos que puede ver
create function public.portal_codigo_uso(cid uuid, sid uuid, accion text) returns void
language sql security definer set search_path = public as $$
  insert into codigos_usos(user_id, codigo_id, suscripcion_id, accion)
  select c.user_id, v.id, v.sid, $3 from portal_clientes pc, codigos_de(pc.cliente_id) v join codigos c on c.id = v.id
  where pc.user_id = auth.uid() and v.id = $1 and v.sid = $2
  on conflict do nothing;
$$;
revoke execute on function public.portal_codigo_uso(uuid,uuid,text) from public, anon;
grant execute on function public.portal_codigo_uso(uuid,uuid,text) to authenticated;

-- Correo de confirmación de Netflix. El mismo correo se lee varias veces y en los dos buzones: solo cuenta una
create function public.codigo_confirmar(p_user uuid, p_correo text, p_en timestamptz) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from codigos where user_id = p_user and correo = lower(trim(p_correo)) and abs(extract(epoch from confirmado_en - p_en)) < 20) then return false; end if;
  update codigos set confirmado_en = p_en where id = (select id from codigos where user_id = p_user and correo = lower(trim(p_correo)) and tipo = 'hogar'
    and confirmado_en is null and recibido_en between p_en - interval '20 minutes' and p_en order by recibido_en desc limit 1);
  return found;
end $$;
revoke execute on function public.codigo_confirmar(uuid,text,timestamptz) from public, anon, authenticated;
grant execute on function public.codigo_confirmar(uuid,text,timestamptz) to service_role;

-- Al confirmarse, el aviso deja de salir en el Portal
create or replace function public.codigos_de(cli uuid) returns table(id uuid, sid uuid)
language sql stable security definer set search_path = public as $$
  select c.id, s.id from codigos c
    join suscripciones s on s.cliente_id = cli and s.estado in ('activa','gratis')
      and (c.suscripcion_id = s.id or (c.tipo = 'codigo' and c.cuenta_id = s.cuenta_id))
    left join planes pl on pl.id = s.plan_id
  where not c.solo_equipo and c.vence_en > now() and c.confirmado_en is null and not coalesce(pl.portal_oculto, false);
$$;

-- La app comprueba que no le falte ninguno
do $$ declare f text := pg_get_functiondef('public.cambios_desde(text,boolean)'::regprocedure); g text; begin
  g := replace(f, '''codigos'', (select count(*) from codigos)', '''codigos'', (select count(*) from codigos), ''codigos_usos'', (select count(*) from codigos_usos)');
  if g = f then raise exception 'cambios_desde cambió: revisar el conteo'; end if;
  execute g;
end $$;
