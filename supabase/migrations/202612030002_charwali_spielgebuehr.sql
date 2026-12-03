begin;

-- Pro Auszahlung ein Buchungsbeleg. Der Gebührenbestand ist die Summe
-- der Gebührenspalte, unabhängig vom Lebenszyklus eines Spielstands.
create table public.charwali_gebuehrenbuchungen (
  hand_id uuid not null,
  runde integer not null check (runde between 1 and 4),
  tisch_id uuid not null,
  gewinner_id uuid not null,
  brutto bigint not null check (brutto >= 0),
  gebuehr bigint not null check (gebuehr >= 0 and gebuehr <= brutto),
  netto bigint generated always as (brutto - gebuehr) stored,
  gebucht_am timestamptz not null default now(),
  primary key (hand_id, runde)
);

alter table public.charwali_gebuehrenbuchungen enable row level security;
revoke all on public.charwali_gebuehrenbuchungen from public, anon, authenticated, service_role;
grant select on public.charwali_gebuehrenbuchungen to service_role;

-- Bereits begonnene Hände laufen zu ihren bisherigen Konditionen weiter.
create function public.charwali_gebuehr_fuer_neue_hand()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if new.spielstatus->>'handId' is not null
     and (tg_op='INSERT' or new.spielstatus->>'handId' is distinct from old.spielstatus->>'handId') then
    new.spielstatus := new.spielstatus || jsonb_build_object('gebuehrProzent',5);
  end if;
  return new;
end
$$;

create trigger charwali_gebuehr_fuer_neue_hand
before insert or update of spielstatus on public.charwali_spiele
for each row execute function public.charwali_gebuehr_fuer_neue_hand();

create function public.charwali_gewinn_buchen(
  p_tisch_id uuid, p_status jsonb, p_runde integer, p_gewinner uuid, p_brutto bigint
)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  topf bigint := (p_status->>'topf')::bigint;
  prozent integer := (p_status->>'gebuehrProzent')::integer;
  bisher_brutto numeric;
  gebuehr bigint := 0;
  tokenstand jsonb;
  abrechnung jsonb;
begin
  select spielstand into strict tokenstand from public.spielstaende where id=p_gewinner for update;
  if coalesce(tokenstand->>'token','') !~ '^[0-9]+$'
     or topf is null or p_brutto is null or p_brutto < 0 or p_brutto > topf then
    raise exception 'Ungültige Token-Abrechnung.';
  end if;

  if prozent is not null then
    bisher_brutto := 4 * (p_status->>'einsatzProSpieler')::numeric - topf;
    if bisher_brutto is null or bisher_brutto < 0 then
      raise exception 'Ungültiger Ausgangstopf für die Spielgebühr.';
    end if;
    -- Ganze Token pro Hand, auch bei vier Teilgewinnen. Die Differenz
    -- der kumulierten Gebühren verhindert Rundungsverluste pro Pack.
    gebuehr := floor((bisher_brutto + p_brutto) * prozent / 100)
      - floor(bisher_brutto * prozent / 100);
    insert into public.charwali_gebuehrenbuchungen (hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
      values ((p_status->>'handId')::uuid,p_runde+1,p_tisch_id,p_gewinner,p_brutto,gebuehr);
    abrechnung := jsonb_build_object('runde',p_runde+1,'gewinnerId',p_gewinner,
      'brutto',p_brutto,'gebuehr',gebuehr,'netto',p_brutto-gebuehr);
  end if;

  update public.spielstaende
    set spielstand=jsonb_set(tokenstand,'{token}',to_jsonb((tokenstand->>'token')::bigint+(p_brutto-gebuehr)),false),
        aktualisiert_am=now()
    where id=p_gewinner;
  return abrechnung;
end
$$;

revoke execute on function public.charwali_gewinn_buchen(uuid,jsonb,integer,uuid,bigint)
  from public, anon, authenticated, service_role;

-- Verwendung der neuen Abrechnung innerhalb derselben Spieltransaktion.
create or replace function public.charwali_spiel_aktion_intern(
  p_tisch_id uuid, p_revision bigint, p_aktion text, p_argumente jsonb
)
returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
<<spielaktion>>
declare
  akteur uuid := auth.uid();
  spiel public.charwali_spiele%rowtype;
  hand public.charwali_spieler_karten%rowtype;
  status jsonb;
  revision bigint;
  sitze uuid[];
  bereit boolean;
  geber uuid;
  phase text;
  runde integer;
  position integer;
  deck jsonb[];
  ziehen uuid[];
  gleichstand uuid[];
  ziehungen jsonb;
  hoechster integer;
  haende jsonb;
  pack_ids jsonb;
  pack_id text;
  pack jsonb;
  packs jsonb := '[]';
  karte jsonb;
  benutzt text[] := '{}';
  wert integer[];
  vorher integer[];
  reihenfolge uuid[];
  fertig jsonb;
  aufdeckungen jsonb;
  gewinner uuid;
  gewinner_wert integer[];
  verlierer uuid;
  verlierer_wert integer[];
  aufdeckung jsonb;
  auszahlung bigint;
  abrechnung jsonb;
  buchung jsonb;
  verteilstart timestamptz;
  naechste_runde boolean := false;
  i integer;
begin
  if akteur is null then raise exception 'Bitte zuerst anmelden.'; end if;
  perform 1 from public.charwali_tische where id=p_tisch_id for update;
  if not found then raise exception 'Tisch nicht gefunden.'; end if;

  perform 1 from public.charwali_sitzplaetze
    where tisch_id=p_tisch_id order by platz_nummer for update;
  select array_agg(s.spieler_id order by s.platz_nummer)
           filter (where s.spieler_id is not null), bool_and(s.bereit)
    into sitze, bereit
    from public.charwali_sitzplaetze s where s.tisch_id=p_tisch_id;
  if not coalesce(akteur=any(sitze),false) then
    raise exception 'Du sitzt nicht an diesem Tisch.';
  end if;

  select * into spiel from public.charwali_spiele where tisch_id=p_tisch_id for update;
  if not found then
    if p_aktion is distinct from 'ziehen' or p_revision is not null then
      raise exception 'Es gibt noch kein Spiel.';
    end if;
    insert into public.charwali_spiele(tisch_id,phase) values(p_tisch_id,'bereit')
      returning * into spiel;
  end if;

  status := spiel.spielstatus;
  revision := (status->>'revision')::bigint;
  geber := spiel.kartengeber_id;
  phase := spiel.phase;
  runde := coalesce((status->>'runde')::integer,0);
  position := coalesce((status->>'aufdeckPosition')::integer,0);

  if revision is null then
    if phase not in ('bereit','warten')
       or coalesce(status->>'einsatzGebucht','false') <> 'false'
       or coalesce(status->>'topf','0') <> '0' then
      if p_aktion = 'verlassen' and phase in ('auswertung','fertig','vierling') then
        perform public.charwali_tisch_verlassen();
        perform public.charwali_abgeschlossenen_tisch_leeren(p_tisch_id);
        return jsonb_build_object('erfolg',true);
      end if;
      raise exception 'Dieser alte Spielstand muss vor der Fortsetzung geprüft werden.';
    end if;
    phase := 'bereit';
  end if;
  if p_aktion is distinct from 'packs_speichern' and p_revision is distinct from revision then
    return jsonb_build_object('erfolg',false,'meldung','Der Tisch wurde aktualisiert. Bitte versuche es erneut.');
  end if;

  if p_aktion = 'verlassen' then
    if phase not in ('auswertung','fertig','vierling') then
      raise exception 'Das Spiel läuft noch.';
    end if;
    perform public.charwali_tisch_verlassen();
    perform public.charwali_abgeschlossenen_tisch_leeren(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  else
    if cardinality(sitze) is distinct from 4
       or (select count(distinct s) from unnest(sitze) s) <> 4 then
      raise exception 'Es werden vier unterschiedliche Spieler benötigt.';
    end if;

    case p_aktion
    when 'ziehen', 'weiterspielen' then
      if p_aktion='ziehen' and (phase<>'bereit' or not coalesce(bereit,false)) then
        raise exception 'Alle vier Spieler müssen bereit sein.';
      elsif p_aktion='weiterspielen' and phase not in ('auswertung','vierling','fertig') then
        raise exception 'Das Spiel läuft noch.';
      end if;

      if p_aktion='weiterspielen' or not (status ? 'handId') then
        if p_aktion='weiterspielen' then
          geber := case when phase='vierling' then geber
                    else (status->'rundeErgebnisse'->-1->>'gewinnerId')::uuid end;
        else
          geber := null;
        end if;
        if not coalesce(geber=any(sitze),false) then geber := null; end if;

        -- Alter Spielstand bleibt bei jeder fehlgeschlagenen Buchung erhalten.
        status := jsonb_build_object('handId',gen_random_uuid(),'runde',0,'topf',0,
          'spielerNamen',(select jsonb_object_agg(s.spieler_id,s.spieler_name)
                         from public.charwali_sitzplaetze s where s.tisch_id=p_tisch_id));
        runde := 0;
        update public.charwali_spiele set spielstatus=status, sortier_start=null, sortier_ende=null
          where id=spiel.id;
        buchung := public.charwali_spiel_einsatz_buchen(p_tisch_id);
        select spielstatus into status from public.charwali_spiele where id=spiel.id;
        status := status || jsonb_build_object('topf',buchung->'topf');
      end if;

      if geber is null then
        ziehen := array(select value::uuid
                       from jsonb_array_elements_text(coalesce(status->'gleichstandSpieler','[]')));
        if cardinality(ziehen)=0 then ziehen := sitze; end if;
        select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
        select max((deck[n]->>'rang')::integer) into hoechster
          from generate_subscripts(ziehen,1) n;
        select jsonb_agg(jsonb_build_object('spielerId',ziehen[n],'karte',deck[n]) order by n),
               array_agg(ziehen[n] order by n) filter (where (deck[n]->>'rang')::integer=hoechster)
          into ziehungen, gleichstand from generate_subscripts(ziehen,1) n;
        if cardinality(gleichstand)=1 then
          geber := gleichstand[1];
          gleichstand := '{}';
        end if;
        status := status || jsonb_build_object('ziehungen',ziehungen,'gleichstandSpieler',gleichstand);
      end if;
      phase := case when geber is null then 'bereit' else 'neuerGeber' end;

    when 'verteilen' then
      if phase <> 'neuerGeber' or geber is distinct from akteur then
        raise exception 'Nur der Kartengeber darf die Karten verteilen.';
      end if;
      select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
      select jsonb_agg(jsonb_build_object('spieler_id',s.spieler_id,'karten',
        (select jsonb_agg(deck[n] order by n) from generate_subscripts(deck,1) n
         where (array_position(sitze,geber)+n-1)%4+1=s.sitz)))
        into haende from unnest(sitze) with ordinality s(spieler_id,sitz);
      perform public.charwali_karten_austeilen(p_tisch_id,haende);
      select spielstatus into status from public.charwali_spiele where id=spiel.id;
      -- Vorlauf für Clients, die den Zustand per Polling empfangen.
      verteilstart := clock_timestamp() + interval '3 seconds';
      update public.charwali_spiele
        set sortier_start=verteilstart + interval '5.2 seconds',
            sortier_ende=verteilstart + interval '95.2 seconds'
        where id=spiel.id;
      status := status || jsonb_build_object('fertigIds','[]'::jsonb,'verteilStart',verteilstart);
      phase := 'verteilen';

    when 'packs_speichern' then
      if phase <> 'verteilen' or p_argumente->>'handId' is distinct from status->>'handId' then
        raise exception 'Dieses Spiel nimmt keine Packs mehr an.';
      end if;
      if status ? 'verteilStart' and clock_timestamp() < spiel.sortier_start then
        raise exception 'Die Karten werden noch verteilt.';
      end if;
      select * into strict hand from public.charwali_spieler_karten
        where tisch_id=p_tisch_id and spieler_id=akteur for update;
      if hand.sortieren_fertig then
        return jsonb_build_object('erfolg',true);
      end if;
      if jsonb_typeof(p_argumente->'packs') is distinct from 'array'
         or jsonb_array_length(p_argumente->'packs')<>4 then
        raise exception 'Es werden vier Packs benötigt.';
      end if;
      for i in 0..3 loop
        pack_ids := p_argumente->'packs'->i;
        if jsonb_typeof(pack_ids) is distinct from 'array' or
           (jsonb_array_length(pack_ids)<>3 and (i<>0 or jsonb_array_length(pack_ids)<>4)) then
          raise exception 'Ungültige Packgröße.';
        end if;
        pack := '[]';
        for pack_id in select value from jsonb_array_elements_text(pack_ids) loop
          select k into karte from jsonb_array_elements(hand.karten) k where k->>'id'=pack_id;
          if not found or pack_id=any(benutzt) then
            raise exception 'Das Pack enthält eine fremde oder doppelte Karte.';
          end if;
          benutzt := array_append(benutzt,pack_id);
          pack := pack || jsonb_build_array(karte);
        end loop;
        wert := public.charwali_pack_wert(pack);
        if wert[1]=0 or vorher < wert then
          raise exception 'Die Packs müssen gültig und nach Stärke sortiert sein.';
        end if;
        vorher := wert;
        packs := packs || jsonb_build_array(pack);
      end loop;
      update public.charwali_spieler_karten h
        set packs=spielaktion.packs, sortieren_fertig=true, aktualisiert_am=now(),
            abgelegte_restkarten=(select coalesce(jsonb_agg(k),'[]') from jsonb_array_elements(hand.karten) k
                                 where not (k->>'id'=any(benutzt)))
        where h.tisch_id=p_tisch_id and h.spieler_id=akteur;
      fertig := status->'fertigIds' || jsonb_build_array(akteur);
      status := status || jsonb_build_object('fertigIds',fertig);
      if jsonb_array_length(fertig)=4 then
        phase := 'runde';
        gewinner := geber;
      end if;

    when 'aufdecken' then
      if phase<>'runde' or position not between 0 and 3
         or status->'aufdeckReihenfolge'->>position is distinct from akteur::text then
        raise exception 'Du bist nicht am Zug.';
      end if;
      if clock_timestamp() < (status->>'rundeStartetAm')::timestamptz then
        raise exception 'Die nächste Runde beginnt gleich.';
      end if;
      select * into strict hand from public.charwali_spieler_karten
        where tisch_id=p_tisch_id and spieler_id=akteur and sortieren_fertig;
      pack := hand.packs->runde;
      aufdeckungen := status->'aktuelleAufdeckungen' || jsonb_build_array(
        jsonb_build_object('spielerId',akteur,'karten',pack));
      position := position+1;
      status := status || jsonb_build_object('aktuelleAufdeckungen',aufdeckungen,'aufdeckPosition',position);
      if position=4 then
        for aufdeckung in select value from jsonb_array_elements(aufdeckungen) loop
          wert := public.charwali_pack_wert(aufdeckung->'karten');
          if gewinner_wert is null or wert >= gewinner_wert then
            gewinner_wert := wert;
            gewinner := (aufdeckung->>'spielerId')::uuid;
          end if;
          if verlierer_wert is null or wert <= verlierer_wert then
            verlierer_wert := wert;
            verlierer := (aufdeckung->>'spielerId')::uuid;
          end if;
        end loop;
        if runde=0 and gewinner_wert[1]=7 then
          auszahlung := (status->>'topf')::bigint;
          geber := gewinner;
          phase := 'vierling';
          status := status || jsonb_build_object('vierlingRang',gewinner_wert[2]);
        else
          auszahlung := (status->>'einsatzProSpieler')::bigint;
          status := jsonb_set(status,'{rundeErgebnisse}',status->'rundeErgebnisse' ||
            jsonb_build_array(jsonb_build_object('gewinnerId',gewinner,'verliererId',verlierer,
                                                'runde',runde+1,'packs',aufdeckungen)));
          if runde=3 then
            phase := 'auswertung';
          else
            naechste_runde := true;
          end if;
        end if;

        abrechnung := public.charwali_gewinn_buchen(p_tisch_id, status, runde, gewinner, auszahlung);
        status := jsonb_set(status,'{topf}',to_jsonb((status->>'topf')::bigint-auszahlung));
        if abrechnung is not null then
          status := status || jsonb_build_object('auszahlungen',
            coalesce(status->'auszahlungen','[]'::jsonb) || jsonb_build_array(abrechnung));
        end if;
      end if;

    else
      raise exception 'Unbekannte Spielaktion.';
    end case;

    if naechste_runde then
      runde := runde+1;
      status := status || jsonb_build_object('rundeStartetAm',clock_timestamp() + interval '3 seconds');
    end if;
    if naechste_runde or (p_aktion='packs_speichern' and phase='runde') then
      select array_agg(sitze[(array_position(sitze,gewinner)+n-1)%4+1] order by n)
        into reihenfolge from generate_series(1,4) n;
      status := status || jsonb_build_object('runde',runde,'aufdeckPosition',0,
        'aufdeckReihenfolge',reihenfolge,'aktuelleAufdeckungen','[]'::jsonb,
        'rundeErgebnisse',coalesce(status->'rundeErgebnisse','[]'));
    end if;
  end if;

  update public.charwali_spiele s
    set spielstatus=status || jsonb_build_object('revision',coalesce(revision,0)+1),
        phase=spielaktion.phase, kartengeber_id=geber,
        aktuelle_runde=runde, aktualisiert_am=now()
    where s.id=spiel.id;
  return jsonb_build_object('erfolg',true);
end
$$;

notify pgrst, 'reload schema';

commit;
