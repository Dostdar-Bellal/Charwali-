-- Nur für eine leere, isolierte Testdatenbank. Stellt den im Repository
-- fehlenden Altbestand bereit, den die Charwali-Migrationen voraussetzen.
create table public.charwali_tische (
  id uuid primary key default gen_random_uuid(), tisch_nummer integer unique, einsatz integer not null
);
create table public.charwali_sitzplaetze (
  id uuid primary key default gen_random_uuid(), tisch_id uuid not null, platz_nummer integer not null,
  spieler_id uuid, spieler_name text, status text not null default 'frei',
  bereit boolean not null default false, zuletzt_aktiv timestamptz,
  unique(tisch_id,platz_nummer)
);
create table public.charwali_spiele (
  id uuid primary key default gen_random_uuid(), tisch_id uuid not null unique, phase text not null,
  kartengeber_id uuid, aktuelle_runde integer, sortier_start timestamptz, sortier_ende timestamptz,
  aktualisiert_am timestamptz, spielstatus jsonb not null default '{}'
);
create table public.charwali_spieler_karten (
  tisch_id uuid not null, spieler_id uuid not null, karten jsonb not null, packs jsonb,
  sortieren_fertig boolean not null default false, aktualisiert_am timestamptz, abgelegte_restkarten jsonb,
  primary key(tisch_id,spieler_id)
);
create table public.spielstaende (id uuid primary key, spielstand jsonb not null, aktualisiert_am timestamptz);
create table public.charwali_profile (id uuid primary key, spieler_name text not null);

grant select on public.charwali_tische, public.charwali_sitzplaetze, public.charwali_spiele,
  public.charwali_spieler_karten, public.spielstaende, public.charwali_profile to authenticated;
alter table public.charwali_spieler_karten enable row level security;
alter table public.spielstaende enable row level security;
alter table public.charwali_sitzplaetze enable row level security;
create policy eigene_karten on public.charwali_spieler_karten for select to authenticated using (spieler_id=auth.uid());
create policy eigenes_guthaben on public.spielstaende for select to authenticated using (id=auth.uid());
create policy sitze_lesen on public.charwali_sitzplaetze for select to authenticated using (true);
create policy eigenen_sitz_aendern on public.charwali_sitzplaetze for update to authenticated
  using (spieler_id=auth.uid()) with check (spieler_id=auth.uid());

create function public.charwali_tisch_verlassen() returns void language sql as $$
  update public.charwali_sitzplaetze set spieler_id=null, spieler_name=null, status='frei',
    bereit=false, zuletzt_aktiv=null where spieler_id=auth.uid()
$$;

create function public.charwali_tisch_beitreten(p_nummer integer)
returns table(tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql as $$
declare
  sitz uuid;
begin
  select p.id into sitz from public.charwali_sitzplaetze p join public.charwali_tische t on t.id=p.tisch_id
    where t.tisch_nummer=p_nummer and (p.spieler_id=auth.uid() or p.spieler_id is null)
    order by (p.spieler_id is not null) desc,p.platz_nummer limit 1 for update of p;
  if not found then raise exception 'Kein freier Platz.'; end if;
  update public.charwali_sitzplaetze p set spieler_id=auth.uid(),status='besetzt',
    spieler_name=(select pr.spieler_name from public.charwali_profile pr where pr.id=auth.uid()),
    zuletzt_aktiv=now() where p.id=sitz;
  return query select p.tisch_id,p_nummer,p.platz_nummer,p.spieler_name
    from public.charwali_sitzplaetze p where p.id=sitz;
end
$$;

create function public.charwali_spiel_einsatz_buchen(p_id uuid) returns jsonb language plpgsql as $$
declare
  bet integer;
begin
  select einsatz into strict bet from public.charwali_tische where id=p_id;
  if exists (
    select 1 from public.charwali_sitzplaetze p left join public.spielstaende s on s.id=p.spieler_id
      where p.tisch_id=p_id and coalesce((s.spielstand->>'token')::integer,-1)<bet
  ) then raise exception 'Ungenügend Guthaben.'; end if;
  update public.spielstaende set spielstand=jsonb_set(spielstand,'{token}',to_jsonb((spielstand->>'token')::integer-bet))
    where id in (select spieler_id from public.charwali_sitzplaetze where tisch_id=p_id);
  update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object('einsatzGebucht',true,'einsatzProSpieler',bet)
    where tisch_id=p_id;
  return jsonb_build_object('topf',4*bet);
end
$$;

create function public.charwali_karten_austeilen(p_id uuid,p_hands jsonb) returns void language sql as $$
  insert into public.charwali_spieler_karten(tisch_id,spieler_id,karten)
    select p_id,(h->>'spieler_id')::uuid,h->'karten' from jsonb_array_elements(p_hands) h
$$;
