-- LUXURY BARBER SHOP — tabla de reservas `equipo`
-- Ejecutar en Supabase > SQL Editor del proyecto owmlgcohirwyihdzdzxo.
--
-- Este script NO elimina ni modifica registros:
--   * crea public.equipo solo si todavía no existe;
--   * las reservas antiguas de public.appointments se conservan tal cual y siguen bloqueando sus horarios;
--   * se puede ejecutar más de una vez sin efectos secundarios.
--
-- Antes de ejecutarlo, reemplaza ADMIN_USER_UUID (dos veces, al final) por el UUID del usuario del barbero
-- (Authentication > Users).
--
-- Cuando la tabla exista, la web empieza a registrar las reservas nuevas en `equipo` automáticamente.

create extension if not exists pgcrypto;

create table if not exists public.equipo (
 id uuid primary key default gen_random_uuid(),
 customer_name text not null check(length(trim(customer_name)) between 2 and 100),
 customer_phone text not null check(length(trim(customer_phone)) between 7 and 25),
 appointment_date date not null,
 start_time time not null,
 status text not null default 'pending' check(status in ('pending','confirmed','cancelled')),
 created_at timestamptz not null default now(),
 constraint equipo_valid_barber_slot check(start_time in ('09:00','09:45','10:30','11:15','12:00','12:45','13:30','14:15','15:00','15:45','16:30','17:15','18:00','18:45','19:30','20:15'))
);

-- Un solo turno activo (pendiente o confirmado) por fecha y hora.
create unique index if not exists equipo_one_active_booking_per_slot
 on public.equipo(appointment_date,start_time) where status in ('pending','confirmed');

-- Un horario ocupado por una reserva antigua de `appointments` tampoco puede volver a reservarse en `equipo`.
create or replace function public.equipo_check_legacy_slot()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.status in ('pending','confirmed') and to_regclass('public.appointments') is not null then
  if exists(select 1 from public.appointments a
            where a.appointment_date=new.appointment_date and a.start_time=new.start_time
              and a.status in ('pending','confirmed')) then
   raise exception 'Horario ocupado' using errcode='23505';
  end if;
 end if;
 return new;
end $$;

create or replace trigger equipo_check_legacy_slot
 before insert or update of appointment_date,start_time,status on public.equipo
 for each row execute function public.equipo_check_legacy_slot();

-- Disponibilidad: devuelve los horarios ocupados de ambas tablas.
create or replace function public.get_booked_slots(p_date date)
returns table(start_time time) language sql stable security definer set search_path=public as $$
 select distinct s.start_time from (
  select e.start_time from public.equipo e where e.appointment_date=p_date and e.status in ('pending','confirmed')
  union all
  select a.start_time from public.appointments a where a.appointment_date=p_date and a.status in ('pending','confirmed')
 ) s order by 1;
$$;
grant execute on function public.get_booked_slots(date) to anon,authenticated;

alter table public.equipo enable row level security;
grant insert on public.equipo to anon,authenticated;
grant select,update on public.equipo to authenticated;

do $$ begin
 -- Los clientes solo pueden crear solicitudes pendientes para hoy (hora de Lima) o fechas futuras,
 -- y nunca para un horario que ya pasó.
 if not exists(select 1 from pg_policies where schemaname='public' and tablename='equipo' and policyname='Public can request appointments') then
  create policy "Public can request appointments" on public.equipo for insert to anon,authenticated
   with check(
    status='pending'
    and (appointment_date > (now() at time zone 'America/Lima')::date
         or (appointment_date = (now() at time zone 'America/Lima')::date
             and start_time > (now() at time zone 'America/Lima')::time))
   );
 end if;
 if not exists(select 1 from pg_policies where schemaname='public' and tablename='equipo' and policyname='Only barber admin can read appointments') then
  create policy "Only barber admin can read appointments" on public.equipo for select to authenticated
   using(auth.uid()='ADMIN_USER_UUID'::uuid);
 end if;
 if not exists(select 1 from pg_policies where schemaname='public' and tablename='equipo' and policyname='Only barber admin can update appointments') then
  create policy "Only barber admin can update appointments" on public.equipo for update to authenticated
   using(auth.uid()='ADMIN_USER_UUID'::uuid) with check(auth.uid()='ADMIN_USER_UUID'::uuid);
 end if;
end $$;
