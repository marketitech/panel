-- 35 · Planes de cuenta y Planes de suscripción. Configuración → Planes se separa en dos pestañas.
-- Plan de cuenta: lo que se le compra a la plataforma (Buena, Excelente…): Perfiles por cuenta y Cupos Oro - Econo - Z.
-- Plan de suscripción: lo que se le vende al cliente (Azul3, Cisne2…): Perfiles del plan, precios, Vigente y Mensaje por plan.
alter table public.planes add column if not exists tipo text not null default 'suscripcion';
alter table public.planes drop constraint if exists planes_tipo_check;
alter table public.planes add constraint planes_tipo_check check (tipo in ('cuenta','suscripcion'));
alter table public.planes add column if not exists cupos_z integer not null default 0;

-- Planes que solo usan cuentas: pasan a Planes de cuenta
update public.planes p set tipo='cuenta'
where exists (select 1 from public.cuentas c where c.plan_id=p.id)
  and not exists (select 1 from public.suscripciones s where s.plan_id=p.id);

-- Planes con los dos papeles (Fantasía, Aventura, Royal, Utopía, Studio, Full, Básico, Paramount, Vix):
-- se crea una copia como plan de cuenta y las cuentas pasan a ella
create temp table _dual on commit drop as
select p.* from public.planes p
where p.tipo='suscripcion'
  and exists (select 1 from public.cuentas c where c.plan_id=p.id)
  and exists (select 1 from public.suscripciones s where s.plan_id=p.id);
create temp table _map (viejo uuid, nuevo uuid) on commit drop;
with ins as (
  insert into public.planes (user_id,plataforma_id,nombre,perfiles,version,regla_no_aplica,portal_oculto,portal_propia,vigente,nota_acceso,campo_nombre,campo_clave,tipo)
  select user_id,plataforma_id,nombre,perfiles,null,regla_no_aplica,portal_oculto,portal_propia,true,nota_acceso,campo_nombre,campo_clave,'cuenta' from _dual
  returning id,plataforma_id,nombre)
insert into _map select d.id, ins.id from ins join _dual d on d.plataforma_id=ins.plataforma_id and d.nombre=ins.nombre;
update public.cuentas c set plan_id=m.nuevo from _map m where c.plan_id=m.viejo;

-- Planes de suscripción que se venden por perfil suelto: Perfiles del plan = 1
update public.planes set perfiles=1
where tipo='suscripcion' and coalesce(perfiles,1)<>1
  and not por_plan and (precio is null or tarifa_plan is null or round(precio)=round(tarifa_plan));

-- Cupos Oro - Econo - Z de los planes de cuenta
update public.planes set cupos_z=2 where tipo='cuenta' and nombre in ('Excelente','Buena');
update public.planes set cupos_z=1 where tipo='cuenta' and nombre='Spotify';
