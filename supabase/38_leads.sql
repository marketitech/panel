-- 38 · Cupones para leads: personas interesadas que aún no son clientes y de quienes no se tiene ningún dato.
-- El cupón se crea sin cliente (para_lead). Al redimirlo en un ingreso queda a nombre del cliente de ese ingreso; si el ingreso se borra, vuelve a quedar sin cliente.
alter table public.cupones add column if not exists para_lead boolean not null default false;
alter table public.cupones add column if not exists nota text;
alter table public.cupones alter column cliente_id drop not null;
alter table public.cupones drop constraint if exists cupones_de_alguien;
alter table public.cupones add constraint cupones_de_alguien check (cliente_id is not null or para_lead);
create or replace function public.cupon_de_lead() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.para_lead then
  if new.estado='redimido' and new.pago_id is not null then
   new.cliente_id := (select cliente_id from pagos where id=new.pago_id and user_id=new.user_id);
  elsif new.estado='disponible' then new.cliente_id := null; end if;
 end if;
 return new; end $$;
drop trigger if exists cupon_de_lead on public.cupones;
create trigger cupon_de_lead before update on public.cupones for each row execute function public.cupon_de_lead();
revoke execute on function public.cupon_de_lead() from public, anon, authenticated;
