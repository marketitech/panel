-- Un comprobante de pago puede cubrir varias suscripciones: todas sus filas de ingreso comparten el mismo número de comprobante (C0001)
create sequence if not exists public.pagos_comprobante_seq;
alter table public.pagos add column if not exists comprobante bigint;
-- Ingresos existentes: los importados (antes del 15/12/26) uno por comprobante; los registrados en la app, agrupados por el momento en que se guardaron juntos
with g as (
  select id, case when created_at < '2026-12-15' then 'i'||id::text else 'g'||created_at::text end k, num from public.pagos where comprobante is null
), o as (
  select k, row_number() over (order by min(num)) rn from g group by k
)
update public.pagos p set comprobante = o.rn from g join o on o.k=g.k where p.id=g.id;
select setval('public.pagos_comprobante_seq', coalesce((select max(comprobante) from public.pagos),0)+1, false);
alter table public.pagos alter column comprobante set default nextval('public.pagos_comprobante_seq');
create index if not exists pagos_comprobante_idx on public.pagos(comprobante);
grant usage, select on sequence public.pagos_comprobante_seq to authenticated;
-- Número nuevo para un comprobante que paga varias suscripciones
create or replace function public.nuevo_comprobante() returns bigint language sql security invoker set search_path = public as $$ select nextval('public.pagos_comprobante_seq') $$;
grant execute on function public.nuevo_comprobante() to authenticated;
