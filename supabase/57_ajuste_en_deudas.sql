-- 57 · Ajuste al pagar una deuda: igual que en las suscripciones, es lo que el cliente pagó de más (+) o de menos (−).
-- A la deuda se le abona el pago sin el ajuste: monto + saldo − ajuste. Por ejemplo, $ 10.080 con ajuste 80 abona $ 10.000.
create or replace function public.pagos_deuda_sync() returns trigger language plpgsql security definer set search_path = public as $$
declare a numeric := 0; n numeric := 0;
begin
  if tg_op in ('UPDATE','DELETE') then a := coalesce(old.monto,0) + coalesce(old.saldo,0) - coalesce(old.ajuste,0); end if;
  if tg_op in ('INSERT','UPDATE') then n := coalesce(new.monto,0) + coalesce(new.saldo,0) - coalesce(new.ajuste,0); end if;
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
create or replace trigger pagos_deuda_sync after insert or delete or update of monto, ajuste, deuda_id, saldo_usos on public.pagos for each row execute function public.pagos_deuda_sync();
