-- 34 · Planes: casilla "Mensaje por plan". En los planes marcados (por ejemplo Cisne, 2 perfiles), el mensaje de pago
-- registrado une en una sola línea los perfiles del mismo cliente, plan y periodo pagados en un comprobante, con el valor total.
alter table public.planes add column if not exists por_plan boolean not null default false;
update public.planes set por_plan = true where nombre = 'Cisne';
