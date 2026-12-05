begin;

alter table public.charwali_gebuehrenbuchungen alter column gewinner_id drop not null;
alter table public.charwali_gebuehrenbuchungen add column grund text not null default 'spielgebuehr',
  add constraint charwali_gebuehr_grund check (
    (grund='spielgebuehr' and gewinner_id is not null) or
    (grund='alle_aufdeckfristen_versaeumt' and gewinner_id is null and gebuehr=brutto)
  );

-- Serialize revealed packs, payments and expiry on the same table row used
-- by dealing and other game actions. Deadlines are never supplied by a client.
create function public.charwali_erste_aufdeckfrist()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if new.phase='runde' and (tg_op='INSERT' or old.phase is distinct from 'runde') then
    new.spielstatus := new.spielstatus || jsonb_build_object(
      'aufdeckenBis', greatest(clock_timestamp(),(new.spielstatus->>'rundeStartetAm')::timestamptz)
        + interval '15 seconds');
  end if;
  return new;
end
$$;

create trigger charwali_erste_aufdeckfrist
before insert or update of phase on public.charwali_spiele
for each row execute function public.charwali_erste_aufdeckfrist();

-- A standalone four-of-a-kind can lose eligibility on the first timeout.
-- In that case the same remaining nine cards supply packs 2 through 4.
create function public.charwali_versaeumter_vierling(p_karten jsonb,p_vierling jsonb)
returns jsonb language sql immutable
set search_path = pg_catalog, public, pg_temp
as $$
  with rest as (
    select k,row_number() over(order by (k->>'rang')::int desc,k->>'id') n
    from jsonb_array_elements(p_karten) k where not p_vierling @> jsonb_build_array(k)
  ), packs as (
    select jsonb_agg(k order by n) pack from rest group by (n-1)/3
  )
  select jsonb_build_array(p_vierling) || jsonb_agg(pack order by public.charwali_pack_wert(pack) desc,pack)
  from packs
$$;

create function public.charwali_aufdecken(p_tisch uuid,p_revision bigint,p_automatisch boolean)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
<<aufdeckung>>
declare
  spiel public.charwali_spiele%rowtype;
  hand public.charwali_spieler_karten%rowtype;
  status jsonb;
  sitze uuid[];
  zeit timestamptz;
  frist timestamptz;
  runde integer;
  zug integer;
  spieler uuid;
  aufdeckungen jsonb;
  gewinner uuid;
  verlierer uuid;
  wert integer[];
  preis bigint;
  buchung jsonb;
  phase text := 'runde';
  geber uuid;
  warnungen jsonb;
  anzahl integer;
  rueckmeldungen jsonb;
  hand_id uuid;
begin
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch and charwali_spiele.phase='runde' for update;
  if not found then return jsonb_build_object('erfolg',p_automatisch,'meldung','Diese Runde ist beendet.'); end if;
  zeit := clock_timestamp();
  status := spiel.spielstatus;
  hand_id := (status->>'handId')::uuid;
  runde := (status->>'runde')::integer;
  zug := (status->>'aufdeckPosition')::integer;
  spieler := (status->'aufdeckReihenfolge'->>zug)::uuid;
  geber := spiel.kartengeber_id;
  frist := (status->>'aufdeckenBis')::timestamptz;
  if hand_id is null or runde is null or zug is null or spieler is null then
    return jsonb_build_object('erfolg',false,'meldung','Dieser Altstand hat keinen gültigen Aufdeckzug.');
  end if;

  if frist is null then
    -- Give existing deployed hands a full first window after installing.
    frist := greatest(zeit,(status->>'rundeStartetAm')::timestamptz) + interval '15 seconds';
    status := status || jsonb_build_object('aufdeckenBis',frist);
    update public.charwali_spiele set spielstatus=status where id=spiel.id;
  end if;
  if p_automatisch and zeit<frist then return jsonb_build_object('erfolg',true); end if;
  if not p_automatisch then
    if spieler is distinct from auth.uid() or p_revision is distinct from (status->>'revision')::bigint then
      return jsonb_build_object('erfolg',false,'meldung','Du bist nicht mehr am Zug.');
    end if;
    if zeit>=frist then
      perform public.charwali_aufdecken(p_tisch,null,true);
      return jsonb_build_object('erfolg',false,'meldung','Die Aufdeckfrist ist abgelaufen.');
    end if;
    if zeit<(status->>'rundeStartetAm')::timestamptz then
      return jsonb_build_object('erfolg',false,'meldung','Die nächste Runde beginnt gleich.');
    end if;
  end if;

  select array_agg(s.spieler_id order by s.platz_nummer) filter (where s.spieler_id is not null)
    into sitze from public.charwali_sitzplaetze s where s.tisch_id=p_tisch;
  if cardinality(sitze) is distinct from 4 or not spieler=any(sitze) then
    return jsonb_build_object('erfolg',false,'meldung','Die ursprüngliche Tischbesetzung fehlt.');
  end if;
  select * into strict hand from public.charwali_spieler_karten
    where tisch_id=p_tisch and spieler_id=spieler and sortieren_fertig;
  aufdeckungen := status->'aktuelleAufdeckungen' || jsonb_build_array(
    jsonb_build_object('spielerId',spieler,'karten',hand.packs->runde,'automatisch',p_automatisch));
  status := status || jsonb_build_object('aktuelleAufdeckungen',aufdeckungen,'aufdeckPosition',zug+1);

  if p_automatisch then
    warnungen := coalesce(status->'verwarnungen','{}');
    anzahl := coalesce((warnungen->>spieler::text)::integer,0)+1;
    status := status || jsonb_build_object(
      'verwarnungen',jsonb_set(warnungen,array[spieler::text],to_jsonb(anzahl)),
      'letzteVerwarnung',jsonb_build_object('spielerId',spieler,'zeit',zeit,'runde',runde,'zug',zug));
    if runde=0 and (public.charwali_pack_wert(hand.packs->0))[1]=7 and hand.packs->1='[]'::jsonb then
      update public.charwali_spieler_karten set
        packs=public.charwali_versaeumter_vierling(hand.karten,hand.packs->0),
        abgelegte_restkarten='[]'
      where tisch_id=p_tisch and spieler_id=spieler;
    end if;
  end if;

  if zug=3 then
    select (a->>'spielerId')::uuid, public.charwali_pack_wert(a->'karten') into gewinner,wert
    from jsonb_array_elements(aufdeckungen) with ordinality x(a,n)
    where not coalesce((a->>'automatisch')::boolean,false)
    order by public.charwali_pack_wert(a->'karten') desc,n desc limit 1;

    if gewinner is null then
      preis := (status->>'topf')::bigint;
      insert into public.charwali_gebuehrenbuchungen (hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr,grund)
        values (hand_id,runde+1,p_tisch,null,preis,preis,'alle_aufdeckfristen_versaeumt');
      update public.charwali_spiele set phase='fertig',spielstatus=status || jsonb_build_object('topf',0)
        where id=spiel.id;
      update public.charwali_sitzplaetze set spieler_id=null,spieler_name=null,bereit=false,
        status='frei',zuletzt_aktiv=null where tisch_id=p_tisch;
      delete from public.charwali_spieler_karten where tisch_id=p_tisch;
      update public.charwali_spiele set phase='bereit',kartengeber_id=null,aktuelle_runde=0,
        sortier_start=null,sortier_ende=null,aktualisiert_am=zeit,
        spielstatus=jsonb_build_object('topf',0,'revision',(status->>'revision')::bigint+1,
          'letzterAbbruch',jsonb_build_object('handId',hand_id,'spielerIds',sitze),
          'letzteVerwarnung',status->'letzteVerwarnung')
        where id=spiel.id;
      return jsonb_build_object('erfolg',true);
    end if;

    if runde=0 and wert[1]=7 then
      preis := (status->>'topf')::bigint;
      phase := 'vierling';
      geber := gewinner;
      status := status || jsonb_build_object('vierlingRang',wert[2]);
    else
      preis := (status->>'einsatzProSpieler')::bigint;
      select (a->>'spielerId')::uuid into verlierer from jsonb_array_elements(aufdeckungen) with ordinality x(a,n)
      order by public.charwali_pack_wert(a->'karten'),n desc limit 1;
      status := status || jsonb_build_object('rundeErgebnisse',coalesce(status->'rundeErgebnisse','[]') ||
        jsonb_build_array(jsonb_build_object('runde',runde+1,'gewinnerId',gewinner,'verliererId',verlierer,'packs',aufdeckungen)));
      if runde=3 then
        phase := 'auswertung';
      else
        runde := runde+1;
        status := status || jsonb_build_object('runde',runde,
          'aufdeckPosition',0,'aktuelleAufdeckungen','[]'::jsonb,
          'aufdeckReihenfolge',public.charwali_training_reihenfolge(sitze,gewinner));
      end if;
    end if;

    buchung := public.charwali_gewinn_buchen(p_tisch,status,case when phase='runde' then runde-1 else runde end,gewinner,preis);
    status := status || jsonb_build_object('topf',(status->>'topf')::bigint-preis);
    if buchung is not null then
      status := status || jsonb_build_object('auszahlungen',coalesce(status->'auszahlungen','[]') || jsonb_build_array(buchung));
    end if;
  end if;
  -- Set the next window after accounting, so a contended balance lock
  -- cannot consume the player's time before the new turn is published.
  zeit := clock_timestamp();
  if phase<>'runde' then
    status := status-'aufdeckenBis';
  elsif zug=3 then
    status := status || jsonb_build_object('rundeStartetAm',zeit + interval '3 seconds',
      'aufdeckenBis',zeit + interval '18 seconds');
  else
    status := status || jsonb_build_object('aufdeckenBis',zeit + interval '15 seconds');
  end if;
  if anzahl=4 then
    rueckmeldungen := coalesce(status->'rueckmeldungen','{}');
    status := status || jsonb_build_object('rueckmeldungen',
      jsonb_set(rueckmeldungen,array[spieler::text],to_jsonb(zeit + interval '60 seconds')));
  end if;
  update public.charwali_spiele set spielstatus=status || jsonb_build_object('revision',(status->>'revision')::bigint+1),
    phase=aufdeckung.phase,kartengeber_id=geber,aktuelle_runde=runde,aktualisiert_am=zeit where id=spiel.id;
  return jsonb_build_object('erfolg',true);
end
$$;

revoke all on function public.charwali_erste_aufdeckfrist(), public.charwali_versaeumter_vierling(jsonb,jsonb),
  public.charwali_aufdecken(uuid,bigint,boolean) from public, anon, authenticated, service_role;
create or replace function public.charwali_administration(p_seite integer default 0)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  berlin timestamp := now() at time zone 'Europe/Berlin';
begin
  if not public.charwali_ist_administrator() then
    raise exception 'Administratorberechtigung erforderlich.' using errcode='42501';
  end if;
  if p_seite is null or p_seite < 0 then
    raise exception 'Ungültige Seite.' using errcode='22023';
  end if;

  return (
    with summen as (
      select grouping(tisch_id) as gesamt, tisch_id, count(*) as buchungen,
        jsonb_build_object(
          'heute', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('day',berlin) at time zone 'Europe/Berlin'),0),
          'woche', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('week',berlin) at time zone 'Europe/Berlin'),0),
          'monat', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('month',berlin) at time zone 'Europe/Berlin'),0),
          'jahr', coalesce(sum(gebuehr) filter (where gebucht_am >= date_trunc('year',berlin) at time zone 'Europe/Berlin'),0),
          'gesamt', coalesce(sum(gebuehr),0)
        ) as einnahmen
      from public.charwali_gebuehrenbuchungen
      group by grouping sets ((), (tisch_id))
    ), abschluesse as (
      select tisch_id,count(*) as spiele from public.charwali_spielabschluesse group by tisch_id
    ), seite as (
      select b.hand_id,b.runde,t.tisch_nummer,b.brutto,b.gebuehr,b.netto,b.gebucht_am,b.grund
      from public.charwali_gebuehrenbuchungen b
      left join public.charwali_tische t on t.id=b.tisch_id
      order by b.gebucht_am desc,b.hand_id desc,b.runde desc
      limit 25 offset (p_seite::bigint*25)
    )
    select jsonb_build_object(
      'einnahmen',s.einnahmen,'buchungenAnzahl',s.buchungen,
      'spiele',(select coalesce(sum(spiele),0) from abschluesse),
      'tische',(select coalesce(jsonb_agg(jsonb_build_object(
        'nummer',t.tisch_nummer,'einnahmen',x.einnahmen,'spiele',coalesce(a.spiele,0)
      ) order by t.tisch_nummer),'[]') from public.charwali_tische t
        left join summen x on x.gesamt=0 and x.tisch_id=t.id
        left join abschluesse a on a.tisch_id=t.id
        where t.tisch_nummer between 1 and 5),
      'buchungen',(select coalesce(jsonb_agg(to_jsonb(seite)
        order by gebucht_am desc,hand_id desc,runde desc),'[]') from seite)
    ) from summen s where s.gesamt=1
  );
end
$$;

notify pgrst, 'reload schema';
commit;
