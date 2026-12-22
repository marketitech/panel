-- 41 · Una suscripción Por cancelar (C) no recibe ingresos.
-- Se impide registrar un ingreso nuevo en ella y pasarle un ingreso de otra suscripción. Corregir un ingreso que ya tenía sigue permitido.
-- Los ingresos que pagan deudas no llevan suscripcion_id, así que no se afectan.
-- Excepción: deshacer un borrado (restaurar_suscripcion) vuelve a unir los ingresos que la suscripción ya tenía.
create or replace function public.pagos_no_por_cancelar() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.suscripcion_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.suscripcion_id is not distinct from old.suscripcion_id then return new; end if;
  if not exists (select 1 from suscripciones where id = new.suscripcion_id and estado = 'por cancelar') then return new; end if;
  if tg_op = 'UPDATE' and old.suscripcion_id is null and exists (
    select 1 from borrados b where b.suscripcion_id = new.suscripcion_id and not b.restaurada and coalesce(b.enlaces->'pagos', '[]'::jsonb) ? new.id::text
  ) then return new; end if;
  raise exception 'La suscripción está Por cancelar: no se registran ingresos. Si el cliente decide seguir, marca su cancelación como Recuperada en Cancelaciones.';
end $$;

drop trigger if exists pagos_no_por_cancelar on public.pagos;
create trigger pagos_no_por_cancelar before insert or update of suscripcion_id on public.pagos
  for each row execute function public.pagos_no_por_cancelar();
