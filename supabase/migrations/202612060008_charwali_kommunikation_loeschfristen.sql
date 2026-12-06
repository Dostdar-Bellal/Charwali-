begin;

create index charwali_tischkommunikation_loeschfrist
  on public.charwali_tischkommunikation (art, erstellt_am, id);

alter table public.charwali_rueckmeldungen
  add column erledigt_am timestamptz,
  add column gemeldeter_spieler_id uuid;

-- Die Moderation behält die Konto-ID auch nach Löschung des Originals.
update public.charwali_rueckmeldungen r set gemeldeter_spieler_id=n.spieler_id
  from public.charwali_tischkommunikation n where r.kategorie='meldung' and r.meldung_id=n.id;
-- Für bereits erledigte Fälle ist das ursprüngliche Abschlussdatum unbekannt.
-- Die Frist beginnt für diesen Altbestand erst mit der Installation.
update public.charwali_rueckmeldungen set erledigt_am=statement_timestamp() where status='erledigt';

create function public.charwali_rueckmeldung_abschluss()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if new.status<>'erledigt' then
    new.erledigt_am := null;
  elsif tg_op='INSERT' or old.status<>'erledigt' then
    new.erledigt_am := clock_timestamp();
  else
    new.erledigt_am := old.erledigt_am;
  end if;
  return new;
end
$$;

create trigger charwali_rueckmeldung_abschluss
before insert or update of status on public.charwali_rueckmeldungen
for each row execute function public.charwali_rueckmeldung_abschluss();

create index charwali_rueckmeldungen_loeschfrist
  on public.charwali_rueckmeldungen (erledigt_am, id) where status='erledigt';

-- Die Meldung kopiert den Beleg in die private Moderationstabelle. Eine
-- angenommene Meldung darf bis zum Abschluss ihres Schreibvorgangs die
-- Originalzeile behalten. Danach haben Kopie und Original eigene Fristen.
create or replace function public.charwali_tischkommunikation_melden(p_tisch uuid,p_nachricht bigint)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  person uuid := auth.uid();
  meldung public.charwali_tischkommunikation%rowtype;
  name text;
begin
  if person is null then raise insufficient_privilege; end if;
  select n.* into meldung from public.charwali_tischkommunikation n
  join public.charwali_sitzplaetze s on s.tisch_id=n.tisch_id and s.eintrittsnummer=any(n.empfang)
  where n.tisch_id=p_tisch and n.id=p_nachricht and n.spieler_id<>person
    and s.platz_nummer between 1 and 4 and s.spieler_id=person
    and n.erstellt_am > statement_timestamp() - case n.art when 'smiley' then interval '5 minutes' else interval '24 hours' end
  for key share of n;
  if not found then raise insufficient_privilege; end if;
  select spieler_name into strict name from public.charwali_profile where id=person;
  perform pg_advisory_xact_lock(1734592501,hashtext(person::text));
  if (select count(*) from public.charwali_rueckmeldungen where spieler_id=person and kategorie='meldung'
      and erstellt_am > clock_timestamp()-interval '1 hour') >= 10 then
    raise exception 'Das Stundenlimit für Meldungen ist erreicht.';
  end if;
  insert into public.charwali_rueckmeldungen(spieler_id,spieler_name,kategorie,nachricht,meldung_id,gemeldeter_spieler_id)
    values (person,name,'meldung', format('%s · Tisch %s · %s: %s', meldung.erstellt_am at time zone 'UTC',
      (select tisch_nummer from public.charwali_tische where id=p_tisch),meldung.spieler_name,meldung.nachricht),meldung.id,meldung.spieler_id)
    on conflict (spieler_id,meldung_id) do nothing;
end
$$;

create function public.charwali_kommunikation_bereinigen()
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  zeit timestamptz := statement_timestamp();
  kategorie text;
begin
  foreach kategorie in array array['smiley','chat'] loop
    with abgelaufen as (
      select id from public.charwali_tischkommunikation
      where art=kategorie and erstellt_am <= zeit -
        case kategorie when 'smiley' then interval '5 minutes' else interval '24 hours' end
      order by erstellt_am,id limit 1000 for update skip locked
    )
    delete from public.charwali_tischkommunikation n using abgelaufen a where n.id=a.id;
  end loop;

  with abgelaufen as (
    select id from public.charwali_rueckmeldungen
    where status='erledigt' and erledigt_am <= zeit - interval '90 days'
    order by erledigt_am,id limit 1000 for update skip locked
  )
  delete from public.charwali_rueckmeldungen r using abgelaufen a where r.id=a.id;
end
$$;

revoke all on function public.charwali_kommunikation_bereinigen(),
  public.charwali_rueckmeldung_abschluss() from public, anon, authenticated, service_role;
revoke delete, truncate on public.charwali_tischkommunikation, public.charwali_rueckmeldungen
  from public, anon, authenticated, service_role;

do $$
begin
  if exists (select from pg_extension where extname='pg_cron') then
    perform cron.schedule('charwali-kommunikation-loeschen','10 seconds',
      'select public.charwali_kommunikation_bereinigen()');
  else
    raise notice 'CHARWALI: Automatische Kommunikationslöschung benötigt pg_cron.';
  end if;
end
$$;

commit;
