-- 38 · Leads: personas interesadas que aún no son clientes (sin documento). Pueden recibir cupones de las ofertas con condición Leads.
-- Al volverse cliente (se registra un cliente con el mismo WhatsApp, o se registra su documento en Ofertas), sus cupones pasan solos a ese cliente.
create table if not exists public.leads(
 id uuid primary key default gen_random_uuid(), user_id uuid not null default cuenta_id(), created_at timestamptz default now(),
 nombre text not null, whatsapp text not null, email text,
 cliente_id uuid references public.clientes(id) on delete set null, convertido_en timestamptz);
create index if not exists leads_cliente on public.leads(cliente_id);
alter table public.leads enable row level security;
drop policy if exists "leads ver datos de mi cuenta" on public.leads;
create policy "leads ver datos de mi cuenta" on public.leads for select using (user_id = (select cuenta_id()));
drop policy if exists "leads crear si no soy lector" on public.leads;
create policy "leads crear si no soy lector" on public.leads for insert with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "leads editar si no soy lector" on public.leads;
create policy "leads editar si no soy lector" on public.leads for update using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector') with check (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');
drop policy if exists "leads eliminar si no soy lector" on public.leads;
create policy "leads eliminar si no soy lector" on public.leads for delete using (user_id = (select cuenta_id()) and (select mi_rol()) <> 'lector');

-- Un cupón es de un cliente o de un lead
alter table public.cupones add column if not exists lead_id uuid references public.leads(id) on delete restrict;
alter table public.cupones alter column cliente_id drop not null;
alter table public.cupones drop constraint if exists cupones_de_alguien;
alter table public.cupones add constraint cupones_de_alguien check (cliente_id is not null or lead_id is not null);
create index if not exists cupones_lead on public.cupones(lead_id);

-- WhatsApp comparable: solo números; a los celulares de Colombia de 10 dígitos se les agrega el 57 (igual que en la app)
create or replace function public.wa_norm(w text) returns text language sql immutable set search_path=public as $$
 select case when d ~ '^3[0-9]{9}$' then '57'||d else d end from (select regexp_replace(coalesce(w,''),'\D','','g') d) x $$;

-- Al unir el lead con un cliente, sus cupones pasan al cliente
create or replace function public.lead_convertido() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.cliente_id is not null and new.cliente_id is distinct from old.cliente_id then
  if not exists(select 1 from clientes where id=new.cliente_id and user_id=new.user_id) then raise exception 'Ese cliente no existe.'; end if;
  new.convertido_en := now();
  update cupones set cliente_id=new.cliente_id where lead_id=new.id and user_id=new.user_id;
 end if;
 return new; end $$;
drop trigger if exists lead_convertido on public.leads;
create trigger lead_convertido before update of cliente_id on public.leads for each row execute function public.lead_convertido();

-- Al registrar un cliente (o cambiarle el WhatsApp) con el número de un lead, se unen solos
create or replace function public.cliente_desde_lead() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if length(wa_norm(new.whatsapp))>=7 then
  update leads set cliente_id=new.id where user_id=new.user_id and cliente_id is null and wa_norm(whatsapp)=wa_norm(new.whatsapp);
 end if;
 return null; end $$;
drop trigger if exists cliente_desde_lead on public.clientes;
create trigger cliente_desde_lead after insert or update of whatsapp on public.clientes for each row execute function public.cliente_desde_lead();
revoke execute on function public.lead_convertido(), public.cliente_desde_lead() from public, anon, authenticated;
alter publication supabase_realtime add table public.leads;
