-- 44: Historial de cambios. Guarda quién creó, editó o borró cada registro, qué dato cambió, el valor anterior y el nuevo.
-- Las contraseñas, los PIN y los datos de las tarjetas nunca se guardan: solo se anota que cambiaron ('***').
-- Solo escribe el disparador; nadie puede editar ni borrar el historial desde la app.
create table public.historial(
  id bigint generated always as identity primary key,
  user_id uuid not null,
  creado_en timestamptz not null default now(),
  por text,
  tabla text not null,
  registro_id uuid,
  accion text not null check (accion in ('crear','editar','borrar')),
  ref text,
  cambios jsonb not null default '{}'
);
create index historial_fecha on public.historial(user_id, creado_en desc);
create index historial_registro on public.historial(registro_id);
alter table public.historial enable row level security;
revoke all on public.historial from anon, authenticated;
grant select on public.historial to authenticated;
create policy historial_ver on public.historial for select to authenticated using (user_id = (select public.cuenta_id()));

create function public.historial_guarda() returns trigger
language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) else '{}'::jsonb end;
        n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) else '{}'::jsonb end;
        f jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
        c jsonb := '{}'; k text; a jsonb; b jsonb; s boolean;
begin
  for k in select jsonb_object_keys(f) loop
    continue when k in ('id','user_id','owner_id','created_at','logo','por');
    a := coalesce(o->k,'null'); b := coalesce(n->k,'null');
    continue when a = b;
    s := k in ('clave','perfil_clave','numero','vence') or (tg_table_name = 'medios_pago' and k = 'codigo');
    if s then
      a := case when a = 'null' then a else '"***"' end;
      b := case when b = 'null' then b else '"***"' end;
    end if;
    c := c || jsonb_build_object(k, jsonb_build_array(a, b));
  end loop;
  if tg_op = 'UPDATE' and c = '{}'::jsonb then return null; end if;
  insert into historial(user_id, por, tabla, registro_id, accion, ref, cambios)
  values (coalesce(f->>'owner_id', f->>'user_id')::uuid,
    (select email from auth.users where id = auth.uid()), tg_table_name, (f->>'id')::uuid,
    case tg_op when 'INSERT' then 'crear' when 'UPDATE' then 'editar' else 'borrar' end,
    case when tg_table_name = 'medios_pago' then coalesce(f->>'abreviatura', f->>'nombre')
         else coalesce(f->>'num', f->>'codigo', f->>'nombre', f->>'email') end, c);
  return null;
exception when others then
  return null;   -- el historial nunca impide guardar un dato
end $$;
revoke execute on function public.historial_guarda() from public, anon, authenticated;

create trigger zz_historial after insert or update or delete on public.clientes for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.cuentas for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.suscripciones for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.pagos for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.gastos for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.deudas for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.cancelaciones for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.planes for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.plataformas for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.medios_pago for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.cuentas_recaudo for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.ofertas for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.cupones for each row execute function public.historial_guarda();
create trigger zz_historial after insert or update or delete on public.equipo for each row execute function public.historial_guarda();
