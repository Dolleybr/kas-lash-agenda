-- Kas Lash Studio · Agenda de reservas
-- Pegar entero en Supabase → SQL Editor → Run

create table if not exists config (
  id int primary key default 1 check (id = 1),
  dias int[] not null default '{1,2,3,4,5,6}',
  inicio text not null default '10:00',
  fin text not null default '18:00',
  whatsapp text default '34664452979',
  antelacion int not null default 30
);
insert into config (id) values (1) on conflict do nothing;

create table if not exists reservas (
  id uuid primary key default gen_random_uuid(),
  fecha date not null,
  hora text not null check (hora ~ '^\d{2}:\d{2}$'),
  nombre text not null check (char_length(nombre) between 2 and 40),
  apellidos text not null check (char_length(apellidos) between 2 and 60),
  telefono text not null check (telefono ~ '^\+\d{9,15}$'),
  servicio text check (char_length(servicio) <= 60),
  creado_en timestamptz not null default now(),
  unique (fecha, hora)              -- impide reservar dos veces la misma hora
);

create table if not exists bloqueos (
  id uuid primary key default gen_random_uuid(),
  fecha date not null,
  hora text,                         -- null = día entero
  unique (fecha, hora)
);

alter table config   enable row level security;
alter table reservas enable row level security;
alter table bloqueos enable row level security;

-- ¿La hora está bloqueada? (se usa al reservar)
create or replace function esta_bloqueado(f date, h text) returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from bloqueos b where b.fecha = f and (b.hora is null or b.hora = h));
$$;

-- Horas ocupadas para la web pública: solo fecha y hora, nunca datos personales
create or replace function horarios_ocupados(desde date, hasta date)
returns table (fecha date, hora text)
language sql security definer set search_path = public stable as $$
  select r.fecha, r.hora from reservas r where r.fecha between desde and hasta
  union all
  select b.fecha, coalesce(b.hora, '*') from bloqueos b where b.fecha between desde and hasta;
$$;
grant execute on function horarios_ocupados(date, date) to anon, authenticated;

-- Público (clientas): leer horario y crear reservas en horas libres y futuras
create policy "config publica" on config for select using (true);
create policy "reservar" on reservas for insert to anon, authenticated
  with check (fecha >= (now() at time zone 'Europe/Madrid')::date and not esta_bloqueado(fecha, hora));

-- Estudio (usuario con sesión): ver, cancelar, bloquear y cambiar horario
create policy "estudio ve reservas"    on reservas for select to authenticated using (true);
create policy "estudio borra reservas" on reservas for delete to authenticated using (true);
create policy "estudio bloqueos"       on bloqueos for all    to authenticated using (true) with check (true);
create policy "estudio horario"        on config   for all    to authenticated using (true) with check (true);

-- Permisos de la API (por si el proyecto no los concede automáticamente)
grant usage on schema public to anon, authenticated;
grant select on config to anon, authenticated;
grant insert on reservas to anon, authenticated;
grant select, delete on reservas to authenticated;
grant select, insert, update, delete on bloqueos to authenticated;
grant insert, update on config to authenticated;
grant execute on function esta_bloqueado(date, text) to anon, authenticated;

-- Citas de 4 h (combo): las dos franjas comparten "grupo"
alter table reservas add column if not exists grupo text;

-- Señal de 20 € (Bizum): marcar si ya está pagada
alter table reservas add column if not exists senal boolean not null default false;
