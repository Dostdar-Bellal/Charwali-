begin;

-- Die Bewertung entspricht src/spielregeln.js. Arrays werden lexikografisch verglichen.
create function public.charwali_pack_wert(p_pack jsonb)
returns integer[]
language sql immutable strict
set search_path = pg_catalog
as $$
  with cards as (
    select (c->>'rang')::integer as rang, c->>'farbe' as farbe
    from jsonb_array_elements(p_pack) c
  ), counts as (
    select rang, count(*) as n from cards group by rang
  ), stats as (
    select array_agg(rang order by rang desc) as r,
           count(*) as n, count(distinct farbe) = 1 as gleiche_farbe
    from cards
  ), hand as (
    select *, (r[1]-r[2]=1 and r[2]-r[3]=1) or r=array[14,3,2] as strasse,
           (select rang from counts order by n desc, rang desc limit 1) as gruppe,
           (select max(n) from counts) as groesse
    from stats
  )
  select case
    when n=4 and groesse=4 then array[7,gruppe]
    when n<>3 then array[0]
    when groesse=3 then array[6,gruppe]
    when gleiche_farbe and strasse then array[5]||r
    when strasse then array[4]||r
    when gleiche_farbe then array[3]||r
    when groesse=2 then array[2,gruppe,(select rang from counts where n=1)]
    else array[1]||r
  end from hand
$$;

create function public.charwali_deck()
returns setof jsonb
language sql immutable
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'rang', rang, 'farbe', farbe, 'symbol', symbol, 'rot', rot,
    'name', namen[rang-1], 'id', farbe||'-'||namen[rang-1]
  )
  from (values ('Pik','♠',false), ('Herz','♥',true),
               ('Karo','♦',true), ('Kreuz','♣',false)) f(farbe,symbol,rot)
  cross join generate_series(2,14) rang
  cross join (select array['2','3','4','5','6','7','8','9','10','B','D','K','A'] namen) w
$$;

create function public.charwali_spiel_aktion(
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
  tokenstand jsonb;
  buchung jsonb;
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
        status := jsonb_build_object('handId',gen_random_uuid(),'runde',0,'topf',0);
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
      status := status || jsonb_build_object('fertigIds','[]'::jsonb);
      phase := 'verteilen';

    when 'packs_speichern' then
      if phase <> 'verteilen' or p_argumente->>'handId' is distinct from status->>'handId' then
        raise exception 'Dieses Spiel nimmt keine Packs mehr an.';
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
          if runde=3 then phase := 'auswertung'; end if;
        end if;

        select spielstand into strict tokenstand from public.spielstaende where id=gewinner for update;
        if coalesce(tokenstand->>'token','') !~ '^[0-9]+$'
           or auszahlung is null or auszahlung<0 or auszahlung>(status->>'topf')::bigint then
          raise exception 'Ungültige Token-Abrechnung.';
        end if;
        update public.spielstaende
          set spielstand=jsonb_set(tokenstand,'{token}',to_jsonb((tokenstand->>'token')::bigint+auszahlung),false),
              aktualisiert_am=now()
          where id=gewinner;
        status := jsonb_set(status,'{topf}',to_jsonb((status->>'topf')::bigint-auszahlung));
      end if;

    when 'naechste_runde' then
      gewinner := (status->'rundeErgebnisse'->-1->>'gewinnerId')::uuid;
      if phase<>'runde' or runde not between 0 and 2 or position<>4
         or gewinner is distinct from akteur then
        raise exception 'Die nächste Runde kann erst nach der Auswertung gestartet werden.';
      end if;
      runde := runde+1;

    else
      raise exception 'Unbekannte Spielaktion.';
    end case;

    if p_aktion='naechste_runde' or (p_aktion='packs_speichern' and phase='runde') then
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

-- Die älteren RPCs bleiben intern nutzbar. Browser verwenden den neuen Einstiegspunkt.
revoke execute on function public.charwali_spiel_einsatz_buchen(uuid),
  public.charwali_karten_austeilen(uuid,jsonb),
  public.charwali_deck(), public.charwali_pack_wert(jsonb),
  public.charwali_spiel_aktion(uuid,bigint,text,jsonb) from public, anon, authenticated;
grant execute on function public.charwali_spiel_aktion(uuid,bigint,text,jsonb) to authenticated;

revoke insert, update, delete, truncate on public.charwali_spiele,
  public.charwali_spieler_karten from public, anon, authenticated;
revoke insert, update, delete, truncate on public.charwali_sitzplaetze from public, anon, authenticated;
grant update(bereit, zuletzt_aktiv) on public.charwali_sitzplaetze to authenticated;

-- Auch bestehende Aufräum- und Beitrittsfunktionen dürfen keine besetzten
-- Plätze einer neuen laufenden Hand räumen. Heartbeat und Bereitschaft bleiben möglich.
create function public.charwali_aktive_sitze_schuetzen()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if old.spieler_id is distinct from new.spieler_id and exists (
    select 1 from public.charwali_spiele s where s.tisch_id=old.tisch_id
      and s.spielstatus ? 'handId'
      and s.phase in ('bereit','neuerGeber','verteilen','runde')
  ) then
    raise exception 'Ein laufendes Spiel behält seine vier Sitzplätze.';
  end if;
  return new;
end
$$;

create trigger charwali_aktive_sitze_schuetzen
before update of spieler_id on public.charwali_sitzplaetze
for each row execute function public.charwali_aktive_sitze_schuetzen();

-- Das bestehende Aufräumen läuft für freie Tische weiter, auch wenn anderswo
-- Spieler einer laufenden Hand die Verbindung verloren haben.
create or replace function public."charwali_sitzplaetze_aufräumen"()
returns integer
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  anzahl integer;
begin
  with freie_sitze as (
    select platz.id
    from public.charwali_sitzplaetze platz
    where platz.spieler_id is not null
      and (platz.zuletzt_aktiv is null or platz.zuletzt_aktiv < now() - interval '90 seconds')
      and not exists (
        select 1 from public.charwali_spiele s where s.tisch_id=platz.tisch_id
          and s.spielstatus ? 'handId'
          and s.phase in ('bereit','neuerGeber','verteilen','runde')
      )
    order by platz.tisch_id, platz.platz_nummer
    for update of platz skip locked
  )
  update public.charwali_sitzplaetze platz
  set spieler_id=null, spieler_name=null, status='frei', bereit=false, zuletzt_aktiv=null
  from freie_sitze
  where platz.id=freie_sitze.id;
  get diagnostics anzahl = row_count;
  return anzahl;
end
$$;

-- Vorhandene Konten, Startguthaben und sonstige Spielstandfelder bleiben erhalten.
create function public.charwali_token_schuetzen()
returns trigger language plpgsql
set search_path = pg_catalog
as $$
begin
  if current_user in ('authenticated','anon')
     and old.spielstand->'token' is distinct from new.spielstand->'token' then
    raise exception 'Token werden durch die Spiellogik gebucht.';
  end if;
  return new;
end
$$;

create trigger charwali_token_schuetzen
before update of spielstand on public.spielstaende
for each row execute function public.charwali_token_schuetzen();

do $$
begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables where pubname='supabase_realtime'
         and schemaname='public' and tablename='charwali_sitzplaetze'
     ) then
    alter publication supabase_realtime add table public.charwali_sitzplaetze;
  end if;
end
$$;

commit;
