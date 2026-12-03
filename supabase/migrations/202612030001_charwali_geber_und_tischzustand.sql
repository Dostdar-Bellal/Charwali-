begin;

-- Die Sitzplätze gehören bei gebuchten oder nicht eindeutig abgerechneten
-- Händen weiterhin der ursprünglichen Besetzung, auch vor dem Austeilen.
create function public.charwali_tisch_freigebbar(p_phase text, p_status jsonb)
returns boolean language sql immutable
set search_path = pg_catalog, public, pg_temp
as $$
  select case
    when p_phase in ('bereit','warten') then
      p_status->>'handId' is null
      and coalesce(p_status->>'topf','0')='0'
      and coalesce(p_status->>'einsatzGebucht','false')='false'
    when p_phase in ('auswertung','fertig','vierling') then
      p_status->>'topf' is not distinct from '0'
    else false
  end
$$;

-- Aufrufer halten Tisch und Sitze gesperrt. Der Nachfolger gehört dem
-- Spieler, der die Hand gewonnen hat, und nicht dessen Sitzplatz.
create or replace function public.charwali_auf_mitspieler_warten(p_tisch_id uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  spiel public.charwali_spiele%rowtype;
  geber uuid;
begin
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch_id for update;
  if not found or not public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus) then
    return;
  end if;

  geber := case when spiel.phase in ('auswertung','fertig')
    then (spiel.spielstatus->'rundeErgebnisse'->-1->>'gewinnerId')::uuid
    else spiel.kartengeber_id end;
  if not exists (
    select 1 from public.charwali_sitzplaetze p
      where p.tisch_id=p_tisch_id and p.spieler_id=geber
  ) then
    geber := null;
  end if;

  if (spiel.phase in ('auswertung','fertig','vierling') and (
        select count(*) from public.charwali_sitzplaetze p
          where p.tisch_id=p_tisch_id and p.spieler_id is not null
      ) < 4)
      or (spiel.phase in ('bereit','warten') and (
        spiel.kartengeber_id is distinct from geber
        or spiel.spielstatus ?| array['ziehungen','gleichstandSpieler','rundeErgebnisse','weiterIds']
      )) then
    update public.charwali_spiele
      set phase='bereit', kartengeber_id=geber, aktuelle_runde=0,
          sortier_start=null, sortier_ende=null, aktualisiert_am=now(),
          spielstatus=jsonb_build_object('topf',0,
            'revision',coalesce((spiel.spielstatus->>'revision')::bigint,0)+1)
      where id=spiel.id;

    delete from public.charwali_spieler_karten where tisch_id=p_tisch_id;
    update public.charwali_sitzplaetze set bereit=false where tisch_id=p_tisch_id and bereit;
  end if;
end
$$;

create function public.charwali_tisch_bereinigen(p_tisch_id uuid)
returns integer language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  anzahl integer;
begin
  perform 1 from public.charwali_tische where id=p_tisch_id and not wartung
    for update skip locked;
  if not found then return 0; end if;

  if exists (
    select 1 from public.charwali_spiele s where s.tisch_id=p_tisch_id
      and not public.charwali_tisch_freigebbar(s.phase,s.spielstatus)
  ) then
    return 0;
  end if;

  perform 1 from public.charwali_sitzplaetze where tisch_id=p_tisch_id
    order by platz_nummer for update;
  update public.charwali_sitzplaetze
    set spieler_id=null, spieler_name=null, status='frei', bereit=false, zuletzt_aktiv=null
    where tisch_id=p_tisch_id and spieler_id is not null
      and coalesce(zuletzt_aktiv, '-infinity'::timestamptz) < now() - interval '90 seconds';
  get diagnostics anzahl = row_count;
  perform public.charwali_auf_mitspieler_warten(p_tisch_id);
  return anzahl;
end
$$;

create or replace function public."charwali_sitzplaetze_aufräumen"()
returns integer language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  tisch uuid;
  anzahl integer := 0;
begin
  for tisch in select id from public.charwali_tische where not wartung order by id loop
    anzahl := anzahl + public.charwali_tisch_bereinigen(tisch);
  end loop;
  return anzahl;
end
$$;

create function public.charwali_tisch_vorschau_aktualisieren(p_tisch_id uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then raise exception 'Bitte zuerst anmelden.'; end if;
  perform public.charwali_tisch_bereinigen(p_tisch_id);
end
$$;

revoke execute on function public.charwali_tisch_bereinigen(uuid)
  from public, anon, authenticated, service_role;
revoke execute on function public.charwali_tisch_vorschau_aktualisieren(uuid) from public, anon;
grant execute on function public.charwali_tisch_vorschau_aktualisieren(uuid) to authenticated;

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
  if not found then raise exception 'Tisch nicht gefunden.'; end if;
  if gesperrt then raise exception 'Vorübergehend nicht verfügbar – Wartungsarbeiten'; end if;

  perform public.charwali_tisch_bereinigen(id_des_tisches);
  if exists (
    select 1 from public.charwali_spiele s
      where s.tisch_id=id_des_tisches
        and (s.phase in ('auswertung','fertig','vierling')
          or not public.charwali_tisch_freigebbar(s.phase,s.spielstatus))
  ) and not exists (
    select 1 from public.charwali_sitzplaetze p
      where p.tisch_id=id_des_tisches and p.spieler_id=auth.uid()
  ) then
    raise exception 'Der Spielstand an diesem Tisch ist noch nicht abgeschlossen.';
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
  alle_bereit boolean;
  buchung jsonb;
  geber uuid;
  zustimmungen jsonb;
  ergebnis jsonb;
begin
  if akteur is null then raise exception 'Bitte zuerst anmelden.'; end if;
  select * into tisch from public.charwali_tische where id=p_tisch_id for update;
  if not found then raise exception 'Tisch nicht gefunden.'; end if;
  if tisch.wartung then raise exception 'Vorübergehend nicht verfügbar – Wartungsarbeiten'; end if;

  if p_aktion is null or p_aktion not in ('ziehen','starten','weiterspielen','verlassen') then
    return public.charwali_spiel_aktion_intern(p_tisch_id,p_revision,p_aktion,p_argumente);
  end if;

  perform 1 from public.charwali_sitzplaetze where tisch_id=p_tisch_id
    order by platz_nummer for update;
  select array_agg(spieler_id order by eintrittsnummer, platz_nummer), bool_and(bereit)
    into sitze, alle_bereit from public.charwali_sitzplaetze
    where tisch_id=p_tisch_id and spieler_id is not null;
  if not coalesce(akteur=any(sitze),false) then
    raise exception 'Du sitzt nicht an diesem Tisch.';
  end if;
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch_id for update;

  if p_aktion='ziehen' then
    if akteur is distinct from sitze[1] then
      raise exception 'Nur der zuerst eingetretene Spieler darf ziehen.';
    end if;
    if spiel.kartengeber_id is not null and spiel.phase='bereit' then
      raise exception 'Der Kartengeber steht bereits fest.';
    end if;
    if spiel.id is not null and not public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus)
       and not coalesce(spiel.phase='bereit' and spiel.spielstatus->>'handId' is not null
         and spiel.spielstatus->>'topf'=(4::bigint*tisch.einsatz)::text
         and spiel.spielstatus->'gleichstandSpieler' <> '[]'::jsonb,false) then
      raise exception 'Der Spielstand an diesem Tisch kann nicht zum Ziehen verwendet werden.';
    end if;
    ergebnis := public.charwali_spiel_aktion_intern(p_tisch_id,p_revision,p_aktion,p_argumente);
    if ergebnis->>'erfolg'='true' and spiel.spielstatus->>'handId' is null then
      if not exists (
        select 1 from public.charwali_spiele s where s.tisch_id=p_tisch_id
          and s.spielstatus->>'topf'=(4::bigint*tisch.einsatz)::text
          and s.spielstatus->>'handId' is not null
      ) then
        raise exception 'Der Einsatz konnte nicht gebucht werden.';
      end if;
      delete from public.charwali_spieler_karten where tisch_id=p_tisch_id;
    end if;
    return ergebnis;
  end if;

  if p_aktion='verlassen' then
    if spiel.id is not null and not public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus) then
      raise exception 'Der Spielstand an diesem Tisch ist noch nicht abgeschlossen.';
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

  if p_aktion='starten' then
    geber := spiel.kartengeber_id;
    if spiel.phase is distinct from 'bereit' or not public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus)
       or geber is distinct from akteur or cardinality(sitze) is distinct from 4
       or (select count(distinct s) from unnest(sitze) s) <> 4 or alle_bereit is distinct from true then
      raise exception 'Alle vier Spieler müssen bereit sein. Nur der Kartengeber darf starten.';
    end if;
    if p_revision is distinct from (spiel.spielstatus->>'revision')::bigint then
      return jsonb_build_object('erfolg',false,'meldung','Der Tisch wurde aktualisiert. Bitte versuche es erneut.');
    end if;
  else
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

  if p_aktion='starten' then
    update public.charwali_spiele
      set spielstatus=jsonb_build_object('handId',gen_random_uuid(),'runde',0,'topf',0,
        'spielerNamen',(select jsonb_object_agg(p.spieler_id,p.spieler_name)
                        from public.charwali_sitzplaetze p where p.tisch_id=p_tisch_id))
      where id=spiel.id;
    buchung := public.charwali_spiel_einsatz_buchen(p_tisch_id);
    update public.charwali_spiele
      set phase='neuerGeber', aktualisiert_am=now(),
          spielstatus=spielstatus || jsonb_build_object('topf',buchung->'topf',
            'revision',coalesce((spiel.spielstatus->>'revision')::bigint,0)+1)
      where id=spiel.id;
    ergebnis := jsonb_build_object('erfolg',true);
  else
    ergebnis := public.charwali_spiel_aktion_intern(p_tisch_id,
      (spiel.spielstatus->>'revision')::bigint,'weiterspielen',p_argumente);
  end if;
  if ergebnis->>'erfolg' is distinct from 'true' or not exists (
    select 1 from public.charwali_spiele s where s.id=spiel.id
      and s.phase='neuerGeber' and s.kartengeber_id=geber
      and s.spielstatus->>'topf'=(4::bigint*tisch.einsatz)::text
  ) then
    raise exception 'Der Einsatz konnte nicht gebucht werden.';
  end if;
  delete from public.charwali_spieler_karten where tisch_id=p_tisch_id;
  return ergebnis;
end
$$;

notify pgrst, 'reload schema';

commit;
