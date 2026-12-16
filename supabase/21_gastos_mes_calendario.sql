-- Gastos: cada 30 días cuentan como un mes de calendario (15/12 + 30 = 15/01); los días que sobran se suman uno a uno.
-- Igual que en Ingresos. La Fecha de renovación de Cuentas (último Hasta de sus gastos) se recalcula con la nueva regla.
create or replace function public.gasto_fin(i date, n integer, u text)
returns date language sql immutable as $$
  select case when i is null or coalesce(n,0)<=0 then null
    when coalesce(u,'días')='días' then (i + make_interval(months=>n/30))::date + (n%30)
    when u='semanas' then i + 7*n
    when u='años' then (i + make_interval(years=>n))::date
    else (i + make_interval(months=>n))::date end $$;

update cuentas c set renovacion=f.fin
from (select cuenta_id, max(gasto_fin(inicio,duracion,unidad)) fin from gastos where registrado is not false group by cuenta_id) f
where f.cuenta_id=c.id and f.fin is not null and c.renovacion is distinct from f.fin;
