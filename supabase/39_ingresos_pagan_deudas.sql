-- 39 · Ingresos que pagan deudas.
-- Un comprobante puede pagar, además de suscripciones, deudas pendientes del cliente.
-- Cada deuda pagada es una fila de ingreso con deuda_id (sin suscripción, para no mover fechas de pago).
-- La deuda se actualiza sola: al registrar el ingreso suma al Abonado (y queda Pagada si se completa);
-- al borrar o cambiar el ingreso, el Abonado se devuelve y vuelve a En mora si queda saldo.
alter table public.pagos add column if not exists deuda_id uuid references public.deudas(id) on delete set null;
create index if not exists pagos_deuda_id_idx on public.pagos(deuda_id);

create or replace function public.pagos_deuda_sync() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('UPDATE','DELETE') and old.deuda_id is not null then
    update deudas set abonado = greatest(0, coalesce(abonado,0) - coalesce(old.monto,0)),
      estado = case when coalesce(monto,0) > 0 and greatest(0, coalesce(abonado,0) - coalesce(old.monto,0)) >= monto then 'pagada' else 'en mora' end
     where id = old.deuda_id;
  end if;
  if tg_op in ('INSERT','UPDATE') and new.deuda_id is not null then
    update deudas set abonado = coalesce(abonado,0) + coalesce(new.monto,0),
      estado = case when coalesce(abonado,0) + coalesce(new.monto,0) >= coalesce(monto,0) then 'pagada' else estado end
     where id = new.deuda_id;
  end if;
  return coalesce(new, old);
end $$;

drop trigger if exists pagos_deuda_sync on public.pagos;
create trigger pagos_deuda_sync after insert or update of monto, deuda_id or delete on public.pagos
  for each row execute function public.pagos_deuda_sync();
