-- 43: Anular un gasto confirmado, con motivo. El gasto sigue en la tabla como Anulado y no cuenta en totales ni en la renovación de la cuenta.
-- Lo pueden hacer Admin y Editor. Los demás datos de un gasto confirmado siguen bloqueados (14_gastos_confirmados_bloqueados.sql).
alter table public.gastos add column if not exists anulado boolean not null default false, add column if not exists anulado_motivo text, add column if not exists anulado_por text, add column if not exists anulado_en timestamptz;

create or replace function public.anular_gasto(p_id uuid, p_motivo text) returns setof public.gastos
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or mi_rol() not in ('admin','editor') then raise exception 'Tu rol es de solo lectura: no puedes anular gastos.'; end if;
  if length(btrim(coalesce(p_motivo,''))) < 3 then raise exception 'Escribe el motivo de la anulación.'; end if;
  return query update gastos set anulado = true, anulado_motivo = btrim(p_motivo), anulado_en = now(),
      anulado_por = (select email from auth.users where id = auth.uid())
    where id = p_id and user_id = cuenta_id() and registrado is not false and not anulado returning *;
  if not found then raise exception 'Ese gasto ya estaba anulado o no se puede anular.'; end if;
end; $$;

create or replace function public.restaurar_gasto(p_id uuid) returns setof public.gastos
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or mi_rol() not in ('admin','editor') then raise exception 'Tu rol es de solo lectura: no puedes cambiar gastos.'; end if;
  return query update gastos set anulado = false, anulado_motivo = null, anulado_por = null, anulado_en = null
    where id = p_id and user_id = cuenta_id() and anulado returning *;
  if not found then raise exception 'Ese gasto no estaba anulado.'; end if;
end; $$;
revoke execute on function public.anular_gasto(uuid,text), public.restaurar_gasto(uuid) from public, anon;
grant execute on function public.anular_gasto(uuid,text), public.restaurar_gasto(uuid) to authenticated;

create or replace function public.gastos_renovacion() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid; f date;
begin
  for c in select x from unnest(array[case when tg_op<>'INSERT' then old.cuenta_id end, case when tg_op<>'DELETE' then new.cuenta_id end]) x where x is not null loop
    select max(gasto_fin(inicio,duracion,unidad)) into f from gastos where cuenta_id=c and registrado is not false and not anulado;
    if f is not null then update cuentas set renovacion=f where id=c and renovacion is distinct from f; end if;
  end loop;
  return null;
end $$;
