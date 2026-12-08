-- psql, als DB-Administrator. Ohne -v freigabe=<Prüfsumme> nur Prüfung.
\set ON_ERROR_STOP on
\if :{?freigabe}
  begin;
  select set_config('charwali_wartung.freigabe', :'freigabe', true);
\else
  begin isolation level repeatable read read only;
  select set_config('charwali_wartung.freigabe', '', true);
\endif
set local search_path = pg_catalog, public, pg_temp;
set local row_security = off;
set local lock_timeout = '5s';
set local timezone = 'UTC';
set local datestyle = 'ISO, YMD';

do $$
declare
  freigabe text := current_setting('charwali_wartung.freigabe');
  soll record;
  tisch public.charwali_tische%rowtype;
  spiel public.charwali_spiele%rowtype;
  sitze jsonb;
  plaetze integer[];
  namen text[];
  privat boolean;
  belegte_tische integer := 0;
  bestand jsonb := '[]'::jsonb;
  kategorie jsonb;
  pruefsumme text;
  guthaben jsonb;
  anzahl bigint;
begin
  if freigabe <> '' then
    if freigabe !~ '^[0-9a-f]{64}$' then
      raise exception 'Freigabe erfordert die vollständige Prüfsumme des Prüflaufs.';
    end if;
    -- Erst sperren, dann Bestand lesen. Keine konkurrierenden Buchungen, Sitzwechsel oder Cron-Schreibvorgänge.
    lock table public.charwali_tische, public.charwali_sitzplaetze, public.charwali_spiele,
      public.charwali_spieler_karten, public.charwali_tischeinladungen, public.charwali_ersatzwarteliste,
      public.spielstaende, public.charwali_gebuehrenbuchungen, public.charwali_profile
      in share row exclusive mode nowait;
    if to_regclass('public.charwali_private_karten') is not null then
      lock table public.charwali_private_karten in share row exclusive mode nowait;
    end if;
  end if;

  if to_regclass('public.charwali_altblockaden_archiv') is not null then
    select a.pruefsumme into pruefsumme from public.charwali_altblockaden_archiv a where a.vorgang='altblockaden-1-2';
    if found then
      if freigabe <> '' and freigabe <> pruefsumme then
        raise exception 'Vorgang bereits mit einer anderen Prüfsumme archiviert.';
      end if;
      raise notice 'Vorgang bereits abgeschlossen (%). Keine Änderung.', pruefsumme;
      return;
    end if;
  end if;

  for soll in select * from (values (1, 5, 'neuerGeber'), (2, 10, 'runde')) as v(nummer, einsatz, phase)
  loop
    select * into strict tisch from public.charwali_tische where tisch_nummer=soll.nummer;
    select * into strict spiel from public.charwali_spiele where tisch_id=tisch.id;
    if tisch.einsatz is distinct from soll.einsatz
      or spiel.phase is distinct from soll.phase or spiel.kartengeber_id is not null
      or spiel.sortier_start is not null or spiel.sortier_ende is not null
      or coalesce(spiel.aktuelle_runde, 0) <> 0
      or jsonb_typeof(spiel.spielstatus) is distinct from 'object'
      or (spiel.spielstatus - array['ziehungen','gleichstandSpieler','kartengeber','revision','runde']) <> '{}'::jsonb
      or spiel.spielstatus->'gleichstandSpieler' is distinct from '[]'::jsonb
      or spiel.spielstatus->>'kartengeber' is distinct from 'Makay'
      or coalesce(spiel.spielstatus->'runde', '0'::jsonb) <> '0'::jsonb
      or coalesce(spiel.spielstatus->>'revision','0') !~ '^[0-9]{1,18}$'
      or jsonb_typeof(spiel.spielstatus->'ziehungen') is distinct from 'array'
    then
      raise exception 'Tisch %: Kein zweifelsfreier historischer Spielstatus.', soll.nummer;
    end if;
    if jsonb_array_length(spiel.spielstatus->'ziehungen') <> 4 then
      raise exception 'Tisch %: Vier historische Kartenziehungen erwartet.', soll.nummer;
    end if;

    select jsonb_agg(to_jsonb(p) order by p.platz_nummer), array_agg(p.platz_nummer order by p.platz_nummer),
      array_agg(f.spieler_name order by f.spieler_name collate "C") filter (where p.spieler_id is not null)
    into sitze, plaetze, namen
    from public.charwali_sitzplaetze p left join public.charwali_profile f on f.id=p.spieler_id
    where p.tisch_id=tisch.id;
    if plaetze is distinct from array[1,2,3,4] or exists (
      select from public.charwali_sitzplaetze p where p.tisch_id=tisch.id and
        (p.bereit is distinct from false
          or p.status is distinct from case when p.spieler_id is null then 'frei' else 'besetzt' end
          or p.zuletzt_aktiv > transaction_timestamp() - interval '60 seconds')
    ) then
      raise exception 'Tisch %: Unerwartete Plätze, Bereitschaft oder aktuelle Anwesenheit.', soll.nummer;
    end if;
    if namen is not null then
      if namen is distinct from array['Bellal','Elham','Makay','Nasir60'] then
        raise exception 'Tisch %: Historische Spielergruppe nicht bestätigt.', soll.nummer;
      end if;
      belegte_tische := belegte_tische + 1;
    end if;

    privat := false;
    if to_regclass('public.charwali_private_karten') is not null then
      -- Unerwartetes historisches Tabellenschema führt ebenfalls zum Abbruch.
      select exists (select from public.charwali_private_karten where spiel_id=spiel.id) into privat;
    end if;
    if privat or exists (select from public.charwali_spieler_karten where tisch_id=tisch.id)
      or exists (select from public.charwali_tischeinladungen where tisch_id=tisch.id)
      or exists (select from public.charwali_ersatzwarteliste where tisch_id=tisch.id and status='wartet')
    then
      raise exception 'Tisch %: Karten, Einladungen oder offene Ersatzvorgänge vorhanden.', soll.nummer;
    end if;

    raise notice 'Technischer Tisch %, Einsatz %, Gruppenplatz %, Wartung %, Phase %, Spieler %.',
      tisch.tisch_nummer, tisch.einsatz, tisch.gruppenplatz, tisch.wartung, spiel.phase, coalesce(namen, array[]::text[]);
    bestand := bestand || jsonb_build_array(jsonb_build_object(
      'tisch', to_jsonb(tisch), 'spiel', to_jsonb(spiel), 'sitze', sitze,
      'spieler_karten', '[]'::jsonb, 'private_karten', '[]'::jsonb));
  end loop;

  if belegte_tische <> 1 then
    raise exception 'Genau einer der beiden historischen Tische muss die vier Altspieler enthalten.';
  end if;
  pruefsumme := encode(sha256(convert_to(bestand::text, 'UTF8')), 'hex');
  if freigabe = '' then
    raise notice 'Prüfsumme für die Freigabe: %', pruefsumme;
    perform set_config('charwali_wartung.bestaetigungswert',pruefsumme,true);
    return;
  end if;
  if freigabe <> pruefsumme then
    raise exception 'Prüfsumme stimmt nicht überein. Prüfung wiederholen.';
  end if;

  select coalesce(jsonb_agg(to_jsonb(s) order by s.id), '[]'::jsonb) into guthaben from public.spielstaende s;
  create table if not exists public.charwali_altblockaden_archiv (
    vorgang text primary key,
    pruefsumme text not null,
    archiviert_am timestamptz not null default now(),
    bestand jsonb not null,
    buchungsbefund text not null
  );
  alter table public.charwali_altblockaden_archiv enable row level security;
  revoke all on public.charwali_altblockaden_archiv from public, anon, authenticated, service_role;
  insert into public.charwali_altblockaden_archiv (vorgang, pruefsumme, bestand, buchungsbefund)
  values ('altblockaden-1-2', pruefsumme, bestand,
    'Historischer Einsatz ungeklärt: Altstatus enthält weder Hand-ID noch dokumentierten Topf oder Buchungsmarker. Keine Kontobuchung vorgenommen.');

  for kategorie in select value from jsonb_array_elements(bestand)
  loop
    tisch.id := (kategorie->'tisch'->>'id')::uuid;
    update public.charwali_spiele set phase='bereit', aktuelle_runde=0, kartengeber_id=null,
      sortier_start=null, sortier_ende=null, aktualisiert_am=now(),
      spielstatus=jsonb_build_object('topf', 0,
        'revision', coalesce((kategorie->'spiel'->'spielstatus'->>'revision')::bigint, 0)+1)
    where tisch_id=tisch.id;
    get diagnostics anzahl = row_count;
    if anzahl <> 1 then raise exception 'Unerwartete Anzahl aktualisierter Spiele.'; end if;
    update public.charwali_sitzplaetze set spieler_id=null, spieler_name=null, status='frei',
      bereit=false, zuletzt_aktiv=null, eintrittsnummer=null where tisch_id=tisch.id;
    get diagnostics anzahl = row_count;
    if anzahl <> 4 then raise exception 'Unerwartete Anzahl aktualisierter Sitze.'; end if;
    update public.charwali_tische set wartung=false, automatisch_inaktiv=false, frei_seit=now() where id=tisch.id;
    if not public.charwali_tisch_vollstaendig_frei(tisch.id, transaction_timestamp()) then
      raise exception 'Tisch ist nach der Korrektur nicht vollständig frei.';
    end if;
  end loop;

  if guthaben is distinct from (select coalesce(jsonb_agg(to_jsonb(s) order by s.id), '[]'::jsonb)
                              from public.spielstaende s) then
    raise exception 'Guthabendatensätze verändert. Die gesamte Freigabe wird zurückgerollt.';
  end if;
  raise notice 'Zwei Alttische archiviert und freigegeben. % vollständige Guthabensätze identisch.',
    jsonb_array_length(guthaben);
end
$$;

-- Machine-readable value for the Windows orchestrator. Only the read-only run sets it.
select current_setting('charwali_wartung.bestaetigungswert',true) as charwali_wert \gset
\if :{?charwali_wert}
  \echo CHARWALI_TISCHFREIGABE :charwali_wert
\endif
commit;
