-- Kontrollierte Datenmigration nach 202612030003, als Datenbank-Admin.
-- Vor Ausführung in derselben Sitzung charwali.freigabe_altgeber_id auf
-- die unabhängig bestätigte UUID des früheren Kartengebers setzen.
begin;
set local lock_timeout = '5s';
set local search_path = pg_catalog, public, pg_temp;

create table if not exists public.charwali_tisch_altstandsarchiv (
  tisch_nummer integer primary key,
  archiviert_am timestamptz not null default now(),
  tisch jsonb not null,
  sitze jsonb not null,
  spiel jsonb not null,
  private_karten jsonb not null,
  buchungsbefund text not null
);
alter table public.charwali_tisch_altstandsarchiv enable row level security;
revoke all on public.charwali_tisch_altstandsarchiv
  from public, anon, authenticated, service_role;

-- Schließt auch neue Kartenzeilen und direkte Sitzänderungen zwischen
-- Prüfung und Freigabe aus. Bei konkurrierenden Schreibvorgängen abbrechen.
lock table public.charwali_tische, public.charwali_sitzplaetze,
  public.charwali_spiele, public.charwali_spieler_karten, public.charwali_profile
  in share row exclusive mode nowait;

do $$
declare
  altgeber uuid := nullif(current_setting('charwali.freigabe_altgeber_id', true), '')::uuid;
  soll record;
  tisch public.charwali_tische%rowtype;
  spiel public.charwali_spiele%rowtype;
  sitze jsonb;
  plaetze integer[];
begin
  if altgeber is null or not exists (select 1 from public.charwali_profile where id=altgeber) then
    raise exception 'Die bestätigte Kartengeber-ID fehlt oder gehört zu keinem Spielerprofil.';
  end if;

  for soll in select * from (values (1, 5, 'neuerGeber'), (2, 10, 'runde'))
    as v(nummer, einsatz, phase)
  loop
    select * into strict tisch from public.charwali_tische where tisch_nummer=soll.nummer;
    select * into strict spiel from public.charwali_spiele where tisch_id=tisch.id;

    if tisch.wartung is distinct from true or tisch.einsatz is distinct from soll.einsatz
      or spiel.phase is distinct from soll.phase
      or spiel.kartengeber_id is distinct from altgeber
    then
      raise exception 'Tisch %: Wartung, Einsatz, Phase oder Kartengeber weicht ab.', soll.nummer;
    end if;

    select jsonb_agg(to_jsonb(p) order by p.platz_nummer),
           array_agg(p.platz_nummer order by p.platz_nummer)
      into sitze, plaetze
      from public.charwali_sitzplaetze p where p.tisch_id=tisch.id;
    if plaetze is distinct from array[1,2,3,4] or exists (
      select 1 from public.charwali_sitzplaetze
      where tisch_id=tisch.id and
        (spieler_id is not null or status is distinct from 'frei' or bereit is distinct from false)
    ) or exists (
      select 1 from public.charwali_spieler_karten where tisch_id=tisch.id
    ) then
      raise exception 'Tisch %: Die vier freien Sitze oder der leere Kartenbestand sind nicht bestätigt.', soll.nummer;
    end if;

    if jsonb_typeof(spiel.spielstatus) is distinct from 'object'
      or spiel.sortier_start is not null or spiel.sortier_ende is not null
      or coalesce(spiel.aktuelle_runde, 0) <> 0
    then
      raise exception 'Tisch %: Ungeklärter Runden- oder Sortierzustand.', soll.nummer;
    end if;

    if (spiel.spielstatus - array['ziehungen','gleichstandSpieler','revision','runde']) <> '{}'::jsonb
      or coalesce(spiel.spielstatus->'gleichstandSpieler', '[]'::jsonb) <> '[]'::jsonb
      or coalesce(spiel.spielstatus->'runde', '0'::jsonb) <> '0'::jsonb
      or coalesce(spiel.spielstatus->>'revision','0') !~ '^[0-9]+$'
      or jsonb_typeof(spiel.spielstatus->'ziehungen') is distinct from 'array'
    then
      raise exception 'Tisch %: Der Altstand enthält abweichende oder ungeklärte Daten.', soll.nummer;
    end if;
    if jsonb_array_length(spiel.spielstatus->'ziehungen') = 0 then
      raise exception 'Tisch %: Die erwarteten alten Kartenziehungen fehlen.', soll.nummer;
    end if;

    insert into public.charwali_tisch_altstandsarchiv
      (tisch_nummer, tisch, sitze, spiel, private_karten, buchungsbefund)
    values (soll.nummer, to_jsonb(tisch), sitze, to_jsonb(spiel), '[]'::jsonb,
      'Historische Einsatzbuchung ungeklärt. Topf und Einsatzbuchung fehlen im Altstand. Keine Kontobuchung vorgenommen.');

    update public.charwali_spiele
      set phase='bereit', kartengeber_id=null, aktuelle_runde=0,
          sortier_start=null, sortier_ende=null, aktualisiert_am=now(),
          spielstatus=jsonb_build_object('topf',0,
            'revision',coalesce((spiel.spielstatus->>'revision')::bigint,0)+1)
      where id=spiel.id;

    update public.charwali_sitzplaetze
      set spieler_name=null, zuletzt_aktiv=null, eintrittsnummer=null
      where tisch_id=tisch.id;
  end loop;

  update public.charwali_tische set wartung=false where tisch_nummer in (1,2);
end
$$;

commit;
