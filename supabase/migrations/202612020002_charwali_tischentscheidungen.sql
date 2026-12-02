begin;

-- Die Eintrittsnummer gehört zur aktuellen Sitzbelegung und bleibt bei
-- Bereitschaftswechseln, Heartbeats und erneutem Aufruf von Beitreten stabil.
create sequence public.charwali_eintrittsnummer;
alter table public.charwali_sitzplaetze add column eintrittsnummer bigint;

-- Für bereits belegte Altsitze ist die Eintrittsreihenfolge nicht gespeichert.
do $$
declare
  alter_sitz public.charwali_sitzplaetze.id%type;
begin
  for alter_sitz in select id from public.charwali_sitzplaetze
    where spieler_id is not null order by tisch_id, platz_nummer
  loop
    update public.charwali_sitzplaetze
      set eintrittsnummer=nextval('public.charwali_eintrittsnummer') where id=alter_sitz;
  end loop;
end
$$;

create function public.charwali_eintritt_erfassen()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if new.spieler_id is null then
    new.eintrittsnummer := null;
  elsif tg_op='INSERT' or new.spieler_id is distinct from old.spieler_id then
    new.eintrittsnummer := nextval('public.charwali_eintrittsnummer');
  end if;
  return new;
end
$$;

create trigger charwali_eintritt_erfassen
before insert or update of spieler_id on public.charwali_sitzplaetze
for each row execute function public.charwali_eintritt_erfassen();

-- Aufrufer halten Tisch und Sitzplätze gesperrt. Nur abgerechnete Hände
-- werden entfernt. Die drei verbleibenden Sitzbelegungen behalten ihr Alter.
create function public.charwali_auf_mitspieler_warten(p_tisch_id uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  update public.charwali_spiele s
    set phase='bereit', kartengeber_id=null, aktuelle_runde=0,
        sortier_start=null, sortier_ende=null, aktualisiert_am=now(),
        spielstatus=jsonb_build_object('topf',0,'revision',coalesce((s.spielstatus->>'revision')::bigint,0)+1)
    where s.tisch_id=p_tisch_id
      and s.phase in ('auswertung','fertig','vierling')
      and s.spielstatus->>'topf'='0';

  if found then
    delete from public.charwali_spieler_karten where tisch_id=p_tisch_id;
    update public.charwali_sitzplaetze set bereit=false where tisch_id=p_tisch_id and bereit;
  end if;
end
$$;

revoke execute on function public.charwali_auf_mitspieler_warten(uuid)
  from public, anon, authenticated, service_role;
revoke execute on function public.charwali_tisch_verlassen() from public, anon, authenticated;

create or replace function public.charwali_tisch_beitreten(p_tisch_nummer integer)
returns table(tisch_id uuid, tisch_nummer integer, platz_nummer integer, spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  id_des_tisches uuid;
  gesperrt boolean;
begin
  if auth.uid() is null then raise exception 'Bitte zuerst anmelden.'; end if;
  select t.id,t.wartung into id_des_tisches,gesperrt from public.charwali_tische t
    where t.tisch_nummer=p_tisch_nummer for update;
  if gesperrt then raise exception 'Vorübergehend nicht verfügbar – Wartungsarbeiten'; end if;

  perform public."charwali_sitzplaetze_aufräumen"();
  perform 1 from public.charwali_sitzplaetze p where p.tisch_id=id_des_tisches
    order by p.platz_nummer for update;
  if (select count(*) from public.charwali_sitzplaetze p
      where p.tisch_id=id_des_tisches and p.spieler_id is not null) < 4 then
    perform public.charwali_auf_mitspieler_warten(id_des_tisches);
  end if;
  if exists (
    select 1 from public.charwali_spiele s
      where s.tisch_id=id_des_tisches and s.phase in ('auswertung','fertig','vierling')
  ) and not exists (
    select 1 from public.charwali_sitzplaetze p
      where p.tisch_id=id_des_tisches and p.spieler_id=auth.uid()
  ) then
    raise exception 'Der vorherige Spielstand an diesem Tisch ist noch nicht abgeschlossen.';
  end if;

  return query select * from public.charwali_tisch_beitreten_intern(p_tisch_nummer);
end
$$;

create or replace function public.charwali_spiel_aktion(
  p_tisch_id uuid, p_revision bigint, p_aktion text, p_argumente jsonb
)
returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  akteur uuid := auth.uid();
  tisch public.charwali_tische%rowtype;
  spiel public.charwali_spiele%rowtype;
  sitze uuid[];
  geber uuid;
  zustimmungen jsonb;
  ergebnis jsonb;
begin
  if akteur is null then raise exception 'Bitte zuerst anmelden.'; end if;
  select * into tisch from public.charwali_tische where id=p_tisch_id for update;
  if not found then raise exception 'Tisch nicht gefunden.'; end if;
  if tisch.wartung then raise exception 'Vorübergehend nicht verfügbar – Wartungsarbeiten'; end if;

  if p_aktion is null or p_aktion not in ('ziehen','weiterspielen','verlassen') then
    return public.charwali_spiel_aktion_intern(p_tisch_id,p_revision,p_aktion,p_argumente);
  end if;

  perform 1 from public.charwali_sitzplaetze where tisch_id=p_tisch_id
    order by platz_nummer for update;
  select array_agg(spieler_id order by eintrittsnummer, platz_nummer)
    into sitze from public.charwali_sitzplaetze
    where tisch_id=p_tisch_id and spieler_id is not null;
  if not coalesce(akteur=any(sitze),false) then
    raise exception 'Du sitzt nicht an diesem Tisch.';
  end if;
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch_id for update;

  if p_aktion='ziehen' then
    if akteur is distinct from sitze[1] then
      raise exception 'Nur der zuerst eingetretene Spieler darf ziehen.';
    end if;
    return public.charwali_spiel_aktion_intern(p_tisch_id,p_revision,p_aktion,p_argumente);
  end if;

  if p_aktion='verlassen' then
    if coalesce(spiel.phase,'bereit') not in ('bereit','warten','auswertung','fertig','vierling')
       or (spiel.phase in ('bereit','warten') and (
         coalesce(spiel.spielstatus ? 'handId',false)
         or coalesce(spiel.spielstatus->>'topf','0') <> '0'
         or coalesce(spiel.spielstatus->>'einsatzGebucht','false') <> 'false'
       )) then
      raise exception 'Das Spiel läuft noch.';
    end if;
    if p_revision is distinct from (spiel.spielstatus->>'revision')::bigint then
      return jsonb_build_object('erfolg',false,'meldung','Der Tisch wurde aktualisiert. Bitte versuche es erneut.');
    end if;
    update public.charwali_sitzplaetze
      set spieler_id=null, spieler_name=null, status='frei', bereit=false, zuletzt_aktiv=null
      where tisch_id=p_tisch_id and spieler_id=akteur;
    perform public.charwali_auf_mitspieler_warten(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  end if;

  -- Unabhängige Zustimmungen gelten nur für die gerade abgerechnete Hand.
  -- Die Tischsperre serialisiert sie mit Austritt, Verteilung und Buchung.
  if spiel.phase is null or spiel.phase not in ('auswertung','vierling','fertig')
     or spiel.spielstatus->>'topf' is distinct from '0'
     or spiel.spielstatus->>'handId' is null
     or p_argumente->>'handId' is distinct from spiel.spielstatus->>'handId' then
    raise exception 'Diese Hand kann nicht fortgesetzt werden.';
  end if;

  geber := case when spiel.phase='vierling' then spiel.kartengeber_id
    else (spiel.spielstatus->'rundeErgebnisse'->-1->>'gewinnerId')::uuid end;
  if cardinality(sitze) <> 4 or (select count(distinct s) from unnest(sitze) s) <> 4
     or not coalesce(geber=any(sitze),false) then
    raise exception 'Zur Fortsetzung werden alle vier Spieler und der neue Kartengeber benötigt.';
  end if;

  zustimmungen := coalesce(spiel.spielstatus->'weiterIds','[]'::jsonb);
  if akteur is distinct from geber then
    if not (zustimmungen ? akteur::text) then
      update public.charwali_spiele
        set spielstatus=spiel.spielstatus || jsonb_build_object(
          'weiterIds',zustimmungen || jsonb_build_array(akteur),
          'revision',(spiel.spielstatus->>'revision')::bigint+1),
          aktualisiert_am=now()
        where id=spiel.id;
    end if;
    return jsonb_build_object('erfolg',true);
  end if;

  if exists (select 1 from unnest(sitze) s where s<>geber and not (zustimmungen ? s::text)) then
    raise exception 'Die drei anderen Spieler müssen zuerst zustimmen.';
  end if;

  -- Dieselben Guthabenzeilen bleiben bis zum Ende der Buchung gesperrt.
  perform 1 from public.spielstaende where id=any(sitze) order by id for update;
  if exists (
    select 1 from unnest(sitze) s(id) left join public.spielstaende g using (id)
    where case when coalesce(g.spielstand->>'token','') ~ '^[0-9]+$'
      then (g.spielstand->>'token')::numeric < tisch.einsatz else true end
  ) then
    raise exception 'Mindestens ein Spieler hat nicht genug Token für den Einsatz.';
  end if;

  ergebnis := public.charwali_spiel_aktion_intern(p_tisch_id,
    (spiel.spielstatus->>'revision')::bigint,'weiterspielen',p_argumente);
  if ergebnis->>'erfolg' is distinct from 'true' or not exists (
    select 1 from public.charwali_spiele s where s.id=spiel.id
      and s.phase='neuerGeber' and s.kartengeber_id=geber
      and s.spielstatus->>'topf'=(4::bigint*tisch.einsatz)::text
  ) then
    raise exception 'Der Einsatz konnte nicht gebucht werden.';
  end if;
  return ergebnis;
end
$$;

notify pgrst, 'reload schema';

commit;
