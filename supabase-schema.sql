-- LUXURY BARBER SHOP — ejecutar una sola vez en Supabase > SQL Editor
create extension if not exists pgcrypto;
create table if not exists public.appointments (
 id uuid primary key default gen_random_uuid(),
 customer_name text not null check(length(trim(customer_name)) between 2 and 100),
 customer_phone text not null check(length(trim(customer_phone)) between 7 and 25),
 appointment_date date not null,
 start_time time not null,
 status text not null default 'pending' check(status in ('pending','confirmed','cancelled')),
 created_at timestamptz not null default now(),
 constraint valid_barber_slot check(start_time in ('09:00','09:45','10:30','11:15','12:00','12:45','13:30','14:15','15:00','15:45','16:30','17:15','18:00','18:45','19:30','20:15'))
);
create unique index if not exists one_active_booking_per_slot on public.appointments(appointment_date,start_time) where status in ('pending','confirmed');
alter table public.appointments enable row level security;
create or replace function public.get_booked_slots(p_date date)
returns table(start_time time) language sql security definer set search_path=public as $$
 select a.start_time from public.appointments a where a.appointment_date=p_date and a.status in ('pending','confirmed') order by a.start_time;
$$;
grant execute on function public.get_booked_slots(date) to anon,authenticated;
grant insert on public.appointments to anon,authenticated;
create policy "Public can request appointments" on public.appointments for insert to anon,authenticated with check(status='pending' and appointment_date>=current_date);
-- Después de crear el usuario del barbero en Authentication > Users,
-- reemplaza ADMIN_USER_UUID por su UUID en las dos políticas siguientes.
create policy "Only barber admin can read appointments" on public.appointments for select to authenticated using(auth.uid()='ADMIN_USER_UUID'::uuid);
create policy "Only barber admin can update appointments" on public.appointments for update to authenticated using(auth.uid()='ADMIN_USER_UUID'::uuid) with check(auth.uid()='ADMIN_USER_UUID'::uuid);
