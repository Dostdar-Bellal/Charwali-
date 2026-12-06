begin;

-- Korrigiert auch Installationen mit der bereits angewendeten Vorgängermigration.
create or replace function public.charwali_startguthaben_anlegen()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  insert into public.spielstaende (id, spielstand, aktualisiert_am)
    select new.id, '{"token":100}'::jsonb, now()
    where exists (select from auth.users u where u.id=new.id)
    on conflict (id) do nothing;
  return new;
end
$$;

create table public.charwali_anzeigen (
  id uuid primary key default gen_random_uuid(),
  partner text not null check (char_length(btrim(partner)) between 1 and 120),
  medienart text not null check (medienart in ('bild', 'video')),
  medien_url text not null check (char_length(medien_url) <= 2048 and medien_url ~ '^https://[^[:space:]]+$'),
  ziel_url text check (char_length(ziel_url) <= 2048 and ziel_url ~ '^https://[^[:space:]]+$'),
  beginn timestamptz not null,
  ende timestamptz not null,
  aktiv boolean not null default false,
  check (isfinite(beginn) and isfinite(ende) and ende > beginn)
);

alter table public.charwali_anzeigen enable row level security;
revoke all on public.charwali_anzeigen from public, anon, authenticated;
grant select, insert, update on public.charwali_anzeigen to authenticated;

create policy charwali_anzeigen_lesen on public.charwali_anzeigen
  for select to authenticated using (
    (aktiv and beginn <= statement_timestamp() and ende > statement_timestamp())
    or (select public.charwali_ist_administrator())
  );

create policy charwali_anzeigen_anlegen on public.charwali_anzeigen
  for insert to authenticated with check ((select public.charwali_ist_administrator()));

create policy charwali_anzeigen_aendern on public.charwali_anzeigen
  for update to authenticated using ((select public.charwali_ist_administrator()))
  with check ((select public.charwali_ist_administrator()));

-- Auch Administratoren sehen in der Lobby nur aktuelle Anzeigen.
create view public.charwali_lobby_anzeigen with (security_invoker = true) as
  select id, partner, medienart, medien_url, ziel_url, beginn, ende
  from public.charwali_anzeigen
  where aktiv and beginn <= statement_timestamp() and ende > statement_timestamp();

revoke all on public.charwali_lobby_anzeigen from public, anon, authenticated;
grant select on public.charwali_lobby_anzeigen to authenticated;

-- Reserviert einen eindeutigen Nachweis pro Anbieterereignis, sobald ein
-- freigegebener Anbieter serverseitig angebunden ist. Alte Einträge bleiben
-- erhalten. Die bestehende Sperre und die Zugriffsrechte bleiben bestehen.
alter table public.charwali_werbebelohnungen
  add column anbieter text,
  add column anbieter_ereignis_id text,
  add constraint charwali_werbebelohnungen_nachweis check (
    (anbieter is null and anbieter_ereignis_id is null)
    or (anbieter is not null and anbieter_ereignis_id is not null
      and char_length(btrim(anbieter)) between 1 and 80
      and char_length(btrim(anbieter_ereignis_id)) between 1 and 255)
  );

create unique index charwali_werbebelohnungen_anbieter_ereignis
  on public.charwali_werbebelohnungen (anbieter, anbieter_ereignis_id)
  where anbieter is not null;

commit;
