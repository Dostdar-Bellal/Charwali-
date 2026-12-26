begin;

-- Virtuelle Konten haben weder Auth-Konto noch Profil oder Login. Ihr
-- Guthaben liegt separat unter einer zufälligen ID in der vorhandenen
-- Buchhaltung, damit Gebühren und Auszahlung denselben Weg nehmen.
create table public.charwali_computerspieler (
  id uuid primary key default gen_random_uuid(),
  tisch_id uuid not null references public.charwali_tische(id),
  platz integer not null check (platz between 1 and 4),
  systemtoken bigint not null default 0 check (systemtoken>=0),
  suche_bis timestamptz, suche_ende timestamptz, vorgaenger uuid, hand uuid,
  beendet_am timestamptz
);
alter table public.charwali_computerspieler enable row level security;
revoke all on public.charwali_computerspieler from public, anon, authenticated, service_role;
alter table public.charwali_sitzplaetze add column computer boolean not null default false;
alter table public.charwali_spieler_karten add column computer boolean not null default false;
-- Der exportierte Charwali-Neu-Altbestand bindet private Karten an auth.users.
-- Die menschliche FK einschließlich ON DELETE CASCADE bleibt erhalten;
-- Computer erhalten eine eigene, ebenso referenzgeprüfte Identität.
alter table public.charwali_spieler_karten
  add column mensch_konto uuid generated always as
    (case when not computer then spieler_id end) stored,
  add column computer_konto uuid generated always as
    (case when computer then spieler_id end) stored,
  add constraint charwali_karten_computer_fk foreign key(computer_konto)
    references public.charwali_computerspieler(id);
do $$
begin
  if exists (select from pg_constraint where conrelid='public.charwali_spieler_karten'::regclass
      and conname='charwali_spieler_karten_spieler_id_fkey') then
    alter table public.charwali_spieler_karten
      drop constraint charwali_spieler_karten_spieler_id_fkey,
      add constraint charwali_karten_mensch_fk foreign key(mensch_konto)
        references auth.users(id) on delete cascade;
  end if;
end
$$;

create function public.charwali_computer_sitzmarkierung()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  new.computer := exists(select from public.charwali_computerspieler c
    where c.id=new.spieler_id and c.tisch_id=new.tisch_id and c.platz=new.platz_nummer and c.beendet_am is null);
  return new;
end
$$;
create trigger charwali_computer_sitzmarkierung
before insert or update of spieler_id on public.charwali_sitzplaetze
for each row execute function public.charwali_computer_sitzmarkierung();

create function public.charwali_computer_kartenmarkierung()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  new.computer := exists(select from public.charwali_computerspieler c
    where c.id=new.spieler_id and c.tisch_id=new.tisch_id and c.beendet_am is null);
  return new;
end
$$;
create trigger charwali_computer_kartenmarkierung
before insert or update of spieler_id on public.charwali_spieler_karten
for each row execute function public.charwali_computer_kartenmarkierung();

-- Ausschließlich ein serverseitig registrierter Computer darf während
-- einer gebuchten Hand den alten Sitz übernehmen. Kein menschlicher Beitritt.
-- Reservierte Identität verwahrt die Karten, darf aber noch nicht spielen.
create function public.charwali_sucht(t uuid) returns boolean language sql
set search_path=pg_catalog,public,pg_temp as $$
 select exists(select from public.charwali_computerspieler c join public.charwali_sitzplaetze s
 on s.spieler_id=c.id where s.tisch_id=t and c.beendet_am is null and c.suche_bis>clock_timestamp())
$$;
revoke all on function public.charwali_sucht(uuid) from public,anon,authenticated;

create or replace function public.charwali_aktive_sitze_schuetzen()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if old.spieler_id is distinct from new.spieler_id and exists (
    select from public.charwali_spiele s where s.tisch_id=old.tisch_id
      and s.spielstatus ? 'handId' and s.phase in ('bereit','neuerGeber','verteilen','runde')
  ) and not (old.computer and new.spieler_id is not null and auth.uid() is not null and new.spieler_id=auth.uid() and exists(
    select from public.charwali_computerspieler where id=old.spieler_id and beendet_am is null and suche_bis>clock_timestamp()
  )) and not (old.spieler_id is not null and not old.computer and exists (
    select from public.charwali_computerspieler c where c.id=new.spieler_id
      and c.tisch_id=old.tisch_id and c.platz=old.platz_nummer and c.beendet_am is null
  )) then
    raise exception 'Ein laufendes Spiel behält seine vier Sitzplätze.';
  end if;
  return new;
end
$$;

-- Die Token-Zufuhr pro Computer wird ausdrücklich und dauerhaft erfasst.
-- Nur vor einer neuen Hand und nur in Höhe des fehlenden Einsatzes.
create function public.charwali_computer_guthaben(p_tisch uuid,p_einsatz integer)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare c record; fehlend bigint;
begin
  for c in select s.spieler_id,g.spielstand from public.charwali_sitzplaetze s
    join public.spielstaende g on g.id=s.spieler_id
    where s.tisch_id=p_tisch and s.computer order by g.id for update of g
  loop
    fehlend := greatest(0,p_einsatz-(c.spielstand->>'token')::bigint);
    if fehlend>0 then
      update public.charwali_computerspieler set systemtoken=systemtoken+fehlend where id=c.spieler_id;
      update public.spielstaende set spielstand=jsonb_set(spielstand,'{token}',to_jsonb(p_einsatz)),
        aktualisiert_am=clock_timestamp() where id=c.spieler_id;
    end if;
  end loop;
end
$$;

create function public.charwali_computer_erstellen(p_tisch uuid,p_platz integer)
returns uuid language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare bot uuid;
begin
  insert into public.charwali_computerspieler(tisch_id,platz) values(p_tisch,p_platz) returning id into bot;
  insert into public.spielstaende(id,spielstand,aktualisiert_am)
    values(bot,'{"token":0,"computer":true}',clock_timestamp());
  update public.charwali_sitzplaetze set spieler_id=bot,spieler_name='Computer '||p_platz,
    status='besetzt',bereit=true,zuletzt_aktiv=clock_timestamp()
    where tisch_id=p_tisch and platz_nummer=p_platz;
  return bot;
end
$$;

-- Nach der Abrechnung dürfen die Karten gelöscht und die Bereitschaften
-- neu gesammelt werden. Der nächste Geber bleibt an seinem Platz.
create function public.charwali_computer_neue_runde(p_tisch uuid,p_geber uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  update public.charwali_spiele set phase='bereit',kartengeber_id=p_geber,aktuelle_runde=0,
    sortier_start=null,sortier_ende=null,aktualisiert_am=clock_timestamp(),
    spielstatus=jsonb_build_object('topf',0,'revision',coalesce((spielstatus->>'revision')::bigint,0)+1)
    where tisch_id=p_tisch;
  delete from public.charwali_spieler_karten where tisch_id=p_tisch;
  update public.charwali_sitzplaetze set bereit=computer where tisch_id=p_tisch;
end
$$;

-- Eine leere menschliche Besetzung darf kein neues Spiel finanzieren.
create function public.charwali_computer_tisch_leeren(p_tisch uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform public.charwali_computer_neue_runde(p_tisch,null);
  update public.charwali_computerspieler set beendet_am=clock_timestamp()
    where tisch_id=p_tisch and beendet_am is null;
  update public.charwali_sitzplaetze set spieler_id=null,spieler_name=null,
    status='frei',bereit=false,zuletzt_aktiv=null where tisch_id=p_tisch and computer;
end
$$;

-- Ein expliziter Austritt aus einer vollen, begonnenen oder abgerechneten
-- Hand übernimmt nur den Sitz. Vorherige Auszahlungen bleiben unverändert.
-- Restzeiten aller offenen Plätze getrennt halten. Die Sitzänderung beendet die Pause.
create function public.charwali_suchuhr(z uuid, pausieren boolean)
returns void language plpgsql set search_path=pg_catalog,public,pg_temp as $$
declare a jsonb; zeit timestamptz; dauer interval; rest numeric;
begin
 select spielstatus into strict a from public.charwali_spiele where tisch_id=z for update;
 zeit:=clock_timestamp();
 if pausieren then
   if a ? 'suchPause' then return; end if;
   update public.charwali_computerspieler set suche_ende=suche_bis,suche_bis='infinity'
     where tisch_id=z and beendet_am is null and suche_bis>zeit;
   if not found then raise exception 'Suche beendet.'; end if;
   select extract(epoch from (max(suche_ende)-zeit)) into rest from public.charwali_computerspieler
     where tisch_id=z and beendet_am is null;
   a:=a||jsonb_build_object('suchPauseGenutzt',true,'suchPause',zeit,'suchRest',rest);
 else
   if not a ? 'suchPause' then return; end if;
   dauer:=zeit-(a->>'suchPause')::timestamptz;
   update public.charwali_computerspieler set suche_bis=suche_ende+dauer,suche_ende=null
     where tisch_id=z and beendet_am is null and suche_ende is not null;
   a:=a-'suchPause'-'suchRest';
   if a->>'aufdeckenBis' is not null then
     a:=a||jsonb_build_object('aufdeckenBis',(a->>'aufdeckenBis')::timestamptz+dauer);
   end if;
   update public.charwali_spiele set sortier_ende=sortier_ende+dauer where tisch_id=z;
 end if;
 update public.charwali_spiele set spielstatus=a||jsonb_build_object('revision',coalesce((a->>'revision')::bigint,0)+1) where tisch_id=z;
end $$;
revoke all on function public.charwali_suchuhr(uuid,boolean) from public,anon,authenticated,service_role;

create function public.charwali_computer_uebernehmen(p_tisch uuid,p_konto uuid,p_revision bigint)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare spiel public.charwali_spiele%rowtype; sitz integer; bot uuid; geber uuid;
  zustand jsonb; feld text; frei boolean; zusatz interval; bis timestamptz;
begin
  select * into strict spiel from public.charwali_spiele where tisch_id=p_tisch for update;
  if p_revision is distinct from (spiel.spielstatus->>'revision')::bigint then
    return jsonb_build_object('erfolg',false,'meldung','Der Tisch wurde aktualisiert. Bitte versuche es erneut.');
  end if;
  select platz_nummer into strict sitz from public.charwali_sitzplaetze
    where tisch_id=p_tisch and spieler_id=p_konto and not computer for update;
  if spiel.spielstatus ? 'suchPause' then
    perform public.charwali_suchuhr(p_tisch,false);
    select * into strict spiel from public.charwali_spiele where tisch_id=p_tisch for update;
  end if;
  zustand := spiel.spielstatus;
  frei := public.charwali_tisch_freigebbar(spiel.phase,zustand);
  if frei and (zustand->>'handId' is null and not exists(select from public.charwali_sitzplaetze
      where tisch_id=p_tisch and computer)) then
    raise exception 'Computerersatz ist erst nach Spielbeginn vorgesehen.';
  end if;
  if not frei and (spiel.phase not in ('bereit','neuerGeber','verteilen','runde')
      or zustand->>'einsatzGebucht' is distinct from 'true'
      or zustand->>'handId' is null) then
    raise exception 'Dieser Spielstand muss zuerst geprüft werden.';
  end if;
  if (select count(spieler_id) from public.charwali_sitzplaetze where tisch_id=p_tisch)<>4 then
    raise exception 'Dieser Tisch hat keine vollständige Besetzung.';
  end if;
  if frei and (coalesce(zustand->'rueckmeldungen','{}')<>'{}' or zustand ? 'ersatzSitze') then
    return jsonb_build_object('erfolg',false,'meldung','Die Rückmeldefrist am Tisch läuft noch.');
  end if;
  geber := case when spiel.phase in ('auswertung','fertig') then
    (zustand->'rundeErgebnisse'->-1->>'gewinnerId')::uuid else spiel.kartengeber_id end;
  if not public.charwali_sucht(p_tisch) then
    zustand:=zustand-'suchPauseGenutzt';
  end if;
  bot := public.charwali_computer_erstellen(p_tisch,sitz);
  if exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch and not computer and spieler_id is not null) then
    bis:=clock_timestamp()+interval '30 seconds';
    select bis-greatest(bis-interval '30 seconds',max(c.suche_bis)) into zusatz
      from public.charwali_computerspieler c where c.tisch_id=p_tisch and c.beendet_am is null;
    update public.charwali_computerspieler set suche_bis=bis,
      vorgaenger=p_konto,hand=(zustand->>'handId')::uuid where id=bot;
    update public.charwali_sitzplaetze set spieler_name='Ersatz gesucht' where spieler_id=bot;
  else
    update public.charwali_computerspieler set suche_bis=null where tisch_id=p_tisch and suche_bis is not null;
  end if;
  if geber=p_konto then geber:=bot; end if;
  if frei then
    if not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch and spieler_id is not null and not computer) then
      perform public.charwali_computer_tisch_leeren(p_tisch);
    else
      perform public.charwali_computer_neue_runde(p_tisch,geber);
      if zustand ? 'suchPauseGenutzt' then
        update public.charwali_spiele set spielstatus=spielstatus||'{"suchPauseGenutzt":true}'::jsonb where id=spiel.id;
      end if;
    end if;
  else
    if public.charwali_sucht(p_tisch) then
      if zustand->>'aufdeckenBis' is not null then
        zustand:=zustand||jsonb_build_object('aufdeckenBis',greatest(clock_timestamp(),(zustand->>'aufdeckenBis')::timestamptz)+zusatz);
      end if;
      update public.charwali_spiele set sortier_ende=sortier_ende+zusatz where id=spiel.id;
    end if;
    -- Die alte Karten-ID verliert sofort ihre RLS-Leseberechtigung.
    update public.charwali_spieler_karten set spieler_id=bot
      where tisch_id=p_tisch and spieler_id=p_konto;
    -- Nur Daten der laufenden Runde umschreiben, nie vergangene
    -- RundeErgebnisse oder Auszahlungen (Buchungsbelege bleiben identisch).
    foreach feld in array array['aufdeckReihenfolge','gleichstandSpieler','fertigIds','ziehungen','aktuelleAufdeckungen'] loop
      if zustand ? feld then
        zustand := jsonb_set(zustand,array[feld],replace((zustand->feld)::text,p_konto::text,bot::text)::jsonb);
      end if;
    end loop;
    zustand:=zustand||jsonb_build_object('spielerNamen',coalesce(zustand->'spielerNamen','{}')||
      jsonb_build_object(bot,'Computer '||sitz),'revision',(zustand->>'revision')::bigint+1,
      'rueckmeldungen',coalesce(zustand->'rueckmeldungen','{}')-p_konto::text);
    update public.charwali_spiele set kartengeber_id=geber,spielstatus=zustand where id=spiel.id;
  end if;
  return jsonb_build_object('erfolg',true);
end
$$;

create or replace function public.charwali_tisch_sortierung(
  p_tisch uuid, p_aktion text, p_argumente jsonb
)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  spiel public.charwali_spiele%rowtype;
  hand public.charwali_spieler_karten%rowtype;
  sitze uuid[];
  fertig uuid[];
  ergebnis jsonb;
  jetzt timestamptz;
  frist timestamptz;
  status jsonb;
  fertig_geaendert boolean := false;
begin
  if public.charwali_sucht(p_tisch) then return jsonb_build_object('erfolg',false,'meldung','Ersatz gesucht – bitte kurz warten.'); end if;
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch and phase='verteilen' for update;
  if not found then
    return jsonb_build_object('erfolg',p_aktion='frist',
      'meldung',case when p_aktion<>'frist' then 'Diese Hand nimmt keine Packs mehr an.' end);
  end if;

  jetzt := clock_timestamp();
  frist := coalesce(spiel.sortier_ende,spiel.sortier_start + interval '90 seconds',
    spiel.aktualisiert_am + interval '90 seconds');
  if p_aktion='frist' and jetzt<frist then return jsonb_build_object('erfolg',true); end if;

  select array_agg(spieler_id order by platz_nummer) filter (where spieler_id is not null)
    into sitze from public.charwali_sitzplaetze where tisch_id=p_tisch;
  if cardinality(sitze) is distinct from 4 or spiel.kartengeber_id is null or not (spiel.kartengeber_id=any(sitze))
     or (select count(*) from public.charwali_spieler_karten where tisch_id=p_tisch and spieler_id=any(sitze))<>4 then
    return jsonb_build_object('erfolg',false,'meldung','Die Kartenverteilung ist noch nicht vollständig.');
  end if;

  if p_aktion='computer' and jetzt>=coalesce(spiel.sortier_start,jetzt) then
    for hand in select h.* from public.charwali_spieler_karten h
      join public.charwali_sitzplaetze s on s.tisch_id=h.tisch_id and s.spieler_id=h.spieler_id
      where h.tisch_id=p_tisch and s.computer and not h.sortieren_fertig
    loop
      perform public.charwali_tisch_packs_abschliessen(p_tisch,hand.spieler_id,
        public.charwali_training_autopacks(hand.karten,hand.sortier_entwurf));
      fertig_geaendert:=true;
    end loop;
  end if;
  if jetzt>=frist then
    for hand in select * from public.charwali_spieler_karten
      where tisch_id=p_tisch and spieler_id=any(sitze) and not sortieren_fertig order by spieler_id
    loop
      ergebnis := public.charwali_tisch_autopacks(hand.karten,hand.sortier_entwurf);
      perform public.charwali_tisch_packs_abschliessen(p_tisch,hand.spieler_id,ergebnis);
    end loop;
    fertig_geaendert := true;
  elsif p_aktion not in ('frist','computer') then
    if not coalesce(auth.uid()=any(sitze),false) then raise insufficient_privilege using message = 'Du sitzt nicht an diesem Tisch.'; end if;
    if p_argumente->>'handId' is distinct from spiel.spielstatus->>'handId' or jetzt<spiel.sortier_start then
      return jsonb_build_object('erfolg',false,'meldung','Diese Hand nimmt noch keine Packs an.');
    end if;
    select * into strict hand from public.charwali_spieler_karten where tisch_id=p_tisch and spieler_id=auth.uid();
    if hand.sortieren_fertig then return jsonb_build_object('erfolg',true); end if;
    ergebnis := public.charwali_training_packs(hand.karten,p_argumente->'packs',p_aktion='packs_speichern');
    if p_aktion='packs_speichern' then
      perform public.charwali_tisch_packs_abschliessen(p_tisch,hand.spieler_id,ergebnis);
      fertig_geaendert := true;
    else
      update public.charwali_spieler_karten set sortier_entwurf=ergebnis where tisch_id=p_tisch and spieler_id=hand.spieler_id;
    end if;
  end if;

  if fertig_geaendert then
    select coalesce(array_agg(spieler_id order by spieler_id),'{}') into fertig
    from public.charwali_spieler_karten where tisch_id=p_tisch and spieler_id=any(sitze) and sortieren_fertig;
    status := spiel.spielstatus || jsonb_build_object('fertigIds',fertig,
      'revision',coalesce((spiel.spielstatus->>'revision')::bigint,0)+1);
    if cardinality(fertig)=4 then
      spiel.phase := 'runde';
      status := status || jsonb_build_object('runde',0,'aufdeckPosition',0,'aktuelleAufdeckungen','[]'::jsonb,
        'rundeErgebnisse','[]'::jsonb,
        'aufdeckReihenfolge',public.charwali_training_reihenfolge(sitze,spiel.kartengeber_id));
    end if;
    update public.charwali_spiele set phase=spiel.phase, spielstatus=status, aktualisiert_am=jetzt where id=spiel.id;
  end if;

  return jsonb_build_object('erfolg',p_aktion in ('frist','computer') or jetzt<frist,
    'meldung',case when p_aktion<>'frist' and jetzt>=frist then 'Die Sortierzeit ist abgelaufen. Die Packs wurden automatisch vervollständigt.' end);
end
$$;


create or replace function public.charwali_aufdecken(p_tisch uuid,p_revision bigint,p_automatisch boolean)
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
  computer_zug boolean;
begin
  if public.charwali_sucht(p_tisch) then return jsonb_build_object('erfolg',false,'meldung','Ersatz gesucht – bitte kurz warten.'); end if;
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
  select exists(select from public.charwali_sitzplaetze s where s.tisch_id=p_tisch
    and s.spieler_id=spieler and s.computer) into computer_zug;
  -- Ein Computer wartet kurz auf die Anzeige der vorherigen Karte,
  -- verliert aber nicht durch die für Menschen geltende Aufdeckfrist.
  if p_automatisch and computer_zug and zeit<greatest(coalesce((status->>'rundeStartetAm')::timestamptz,'-infinity'),
      spiel.aktualisiert_am + interval '1 second') then return jsonb_build_object('erfolg',true); end if;
  if p_automatisch and not computer_zug and zeit<frist then return jsonb_build_object('erfolg',true); end if;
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
    jsonb_build_object('spielerId',spieler,'karten',hand.packs->runde,'automatisch',p_automatisch and not computer_zug));
  status := status || jsonb_build_object('aktuelleAufdeckungen',aufdeckungen,'aufdeckPosition',zug+1);

  if p_automatisch and not computer_zug then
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


create or replace function public.charwali_tisch_bereinigen(p_tisch_id uuid)
returns integer language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  anzahl integer;
begin
  if public.charwali_sucht(p_tisch_id) then return 0; end if;
  perform 1 from public.charwali_tische where id=p_tisch_id and not wartung
    for update skip locked;
  if not found then return 0; end if;

  if exists (
    select 1 from public.charwali_spiele s where s.tisch_id=p_tisch_id
      and (not public.charwali_tisch_freigebbar(s.phase,s.spielstatus)
        or coalesce(s.spielstatus->'rueckmeldungen','{}')<>'{}' or s.spielstatus ? 'ersatzSitze')
  ) then
    return 0;
  end if;

  perform 1 from public.charwali_sitzplaetze where tisch_id=p_tisch_id
    order by platz_nummer for update;
  update public.charwali_sitzplaetze
    set spieler_id=null, spieler_name=null, status='frei', bereit=false, zuletzt_aktiv=null
    where tisch_id=p_tisch_id and spieler_id is not null and not computer
      and coalesce(zuletzt_aktiv, '-infinity'::timestamptz) <= clock_timestamp() - case when exists (select from public.charwali_spiele g
        where g.tisch_id=p_tisch_id and g.phase in ('auswertung','vierling','fertig'))
        then interval '90 seconds' else interval '60 seconds' end
      and not exists (select from public.charwali_spiele g where g.tisch_id=p_tisch_id
        and g.phase in ('auswertung','vierling','fertig') and (g.spielstatus->'verwarnungen') ? spieler_id::text);
  get diagnostics anzahl = row_count;
  if exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and computer) then
    if not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and spieler_id is not null and not computer) then
      perform public.charwali_computer_tisch_leeren(p_tisch_id);
    elsif anzahl>0 then
      -- Existing timeout rules continue to govern human disconnects.
      perform public.charwali_auf_mitspieler_warten(p_tisch_id);
      update public.charwali_sitzplaetze set bereit=true where tisch_id=p_tisch_id and computer;
    end if;
  else
    perform public.charwali_auf_mitspieler_warten(p_tisch_id);
  end if;
  return anzahl;
end
$$;


-- In gemischten Händen bleibt die Buchhaltung identisch: vier Einsätze,
-- ein Pot, die bestehende Rundenauszahlung und Gebühr. Die normale
-- Vier-Menschen-RPC bleibt unverändert.
create function public.charwali_computer_hand_starten(p_tisch uuid,p_geber uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare spiel public.charwali_spiele%rowtype; einsatz integer; sitze uuid[]; status jsonb;
begin
  select t.einsatz into strict einsatz from public.charwali_tische t where t.id=p_tisch and not wartung for update;
  select * into strict spiel from public.charwali_spiele where tisch_id=p_tisch for update;
  if not public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus)
     or coalesce(spiel.spielstatus->'rueckmeldungen','{}')<>'{}' or spiel.spielstatus ? 'ersatzSitze' then
    raise exception 'Die vorherige Hand ist nicht abgeschlossen.';
  end if;
  select array_agg(spieler_id order by platz_nummer) into sitze from public.charwali_sitzplaetze
    where tisch_id=p_tisch and spieler_id is not null;
  if cardinality(sitze) is distinct from 4 or (select count(distinct x) from unnest(sitze) x)<>4
     or not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch and spieler_id is not null and not computer)
     or (p_geber is not null and not p_geber=any(sitze)) then
    raise exception 'Ungültige Besetzung für Computerersatz.';
  end if;
  -- Erst tatsächliche Deckung der Menschen prüfen, dann Systemtoken zuführen.
  perform from public.spielstaende where id=any(sitze) order by id for update;
  if exists(select from public.charwali_sitzplaetze s left join public.spielstaende g on g.id=s.spieler_id
      where s.tisch_id=p_tisch and not s.computer and
      case when g.spielstand->>'token' ~ '^[0-9]+$' then (g.spielstand->>'token')::numeric<einsatz else true end) then
    raise exception 'Mindestens ein Spieler hat nicht genug Token für den Einsatz.';
  end if;
  perform public.charwali_computer_guthaben(p_tisch,einsatz);
  if (select count(*) from public.spielstaende where id=any(sitze))<>4 then raise exception 'Guthaben fehlt.'; end if;
  update public.spielstaende set spielstand=jsonb_set(spielstand,'{token}',to_jsonb((spielstand->>'token')::bigint-einsatz)),
    aktualisiert_am=clock_timestamp() where id=any(sitze);
  status:=jsonb_build_object('handId',gen_random_uuid(),'runde',0,'topf',4::bigint*einsatz,
    'einsatzGebucht',true,'einsatzProSpieler',einsatz,'einsatzGebuchtAm',clock_timestamp(),
    'revision',coalesce((spiel.spielstatus->>'revision')::bigint,0)+1,
    'spielerNamen',(select jsonb_object_agg(spieler_id,spieler_name) from public.charwali_sitzplaetze where tisch_id=p_tisch));
  if p_geber is null then status:=status||jsonb_build_object('gleichstandSpieler',sitze); end if;
  delete from public.charwali_spieler_karten where tisch_id=p_tisch;
  update public.charwali_spiele set phase=case when p_geber is null then 'bereit' else 'neuerGeber' end,
    kartengeber_id=p_geber,aktuelle_runde=0,sortier_start=null,sortier_ende=null,
    spielstatus=status,aktualisiert_am=clock_timestamp() where id=spiel.id;
end
$$;

create function public.charwali_computer_ziehen(p_tisch uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare spiel public.charwali_spiele%rowtype; kandidaten uuid[]; deck jsonb[]; gleichstand uuid[];
  ziehungen jsonb; hoechster integer;
begin
  select * into strict spiel from public.charwali_spiele where tisch_id=p_tisch and phase='bereit' for update;
  if spiel.spielstatus->>'einsatzGebucht' is distinct from 'true'
      or spiel.kartengeber_id is not null then raise exception 'Keine offene Ziehung.'; end if;
  select array_agg(value::uuid order by n) into kandidaten
    from jsonb_array_elements_text(spiel.spielstatus->'gleichstandSpieler') with ordinality x(value,n);
  if coalesce(cardinality(kandidaten),0) not between 2 and 4 or
    (select count(*) from public.charwali_sitzplaetze where tisch_id=p_tisch and spieler_id=any(kandidaten))<>cardinality(kandidaten)
    then raise exception 'Ungültige Ziehung.'; end if;
  select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
  select max((deck[n]->>'rang')::integer) into hoechster from generate_subscripts(kandidaten,1) n;
  select jsonb_agg(jsonb_build_object('spielerId',kandidaten[n],'karte',deck[n]) order by n),
    array_agg(kandidaten[n] order by n) filter(where (deck[n]->>'rang')::integer=hoechster)
    into ziehungen,gleichstand from generate_subscripts(kandidaten,1) n;
  update public.charwali_spiele set
    phase=case when cardinality(gleichstand)=1 then 'neuerGeber' else 'bereit' end,
    kartengeber_id=case when cardinality(gleichstand)=1 then gleichstand[1] end,
    spielstatus=spiel.spielstatus||jsonb_build_object('ziehungen',ziehungen,
      'gleichstandSpieler',case when cardinality(gleichstand)=1 then '{}'::uuid[] else gleichstand end,
      'revision',(spiel.spielstatus->>'revision')::bigint+1),
    aktualisiert_am=clock_timestamp() where id=spiel.id;
end
$$;

-- Ein Tick führt höchstens einen normalen Aufdeckzug aus. Der Tischlock
-- verhindert doppelte Aktionen zwischen Browsern und dem bereits vorhandenen Cron.
create or replace function public.charwali_gebuchte_hand_fortsetzen(
  p_tisch_id uuid,p_revision bigint,p_automatisch boolean
)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  spiel public.charwali_spiele%rowtype;
  status jsonb;
  sitze uuid[];
  letzte_aktivitaet timestamptz;
  einsatz integer;
  deck jsonb[];
  haende jsonb;
  verteilstart timestamptz;
  gespeicherte_haende integer;
  kandidaten uuid[];
  gleichstand uuid[];
  ziehungen jsonb;
  hoechster integer;
begin
  if public.charwali_sucht(p_tisch_id) then return jsonb_build_object('erfolg',false,'meldung','Ersatz gesucht – bitte kurz warten.'); end if;
  select t.einsatz into einsatz from public.charwali_tische t
    where t.id=p_tisch_id and not t.wartung and not t.automatisch_inaktiv for update;
  if not found then return jsonb_build_object('erfolg',false,'meldung','Dieser Tisch ist nicht verfügbar.'); end if;

  perform from public.charwali_sitzplaetze where tisch_id=p_tisch_id order by platz_nummer for update;
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch_id for update;
  if not found or spiel.phase not in ('bereit','neuerGeber') then
    return jsonb_build_object('erfolg',false,'meldung','Die Verteilung ist nicht mehr offen.');
  end if;

  status := spiel.spielstatus;
  if not p_automatisch then
    if spiel.phase<>'neuerGeber' or auth.uid() is null or spiel.kartengeber_id is distinct from auth.uid() then
      raise insufficient_privilege using message='Nur der Kartengeber darf die Karten verteilen.';
    end if;
    if p_revision is distinct from (status->>'revision')::bigint then
      return jsonb_build_object('erfolg',false,'meldung','Der Tisch wurde aktualisiert. Bitte versuche es erneut.');
    end if;
  end if;

  select array_agg(spieler_id order by platz_nummer),max(zuletzt_aktiv) into sitze,letzte_aktivitaet
    from public.charwali_sitzplaetze where tisch_id=p_tisch_id and spieler_id is not null;
  if cardinality(sitze) is distinct from 4 or (select count(distinct s) from unnest(sitze) s)<>4
      or spiel.aktuelle_runde is distinct from 0
      or status->>'handId' is null or status->>'einsatzGebucht' is distinct from 'true'
      or coalesce(status->>'einsatzProSpieler',einsatz::text) !~ '^[1-9][0-9]*$'
      or status->>'topf' is distinct from (4 * coalesce(status->>'einsatzProSpieler',einsatz::text)::numeric)::text
      or (status ? 'spielerNamen' and not ((status->'spielerNamen') ?& array(select unnest(sitze)::text)))
      or exists (select from public.charwali_spieler_karten where tisch_id=p_tisch_id) then
    return jsonb_build_object('erfolg',false,'meldung','Dieser gebuchte Spielstand muss geprüft werden.');
  end if;

  if spiel.phase='bereit' then
    -- Nach einem Gleichstand gelten weiter dieselben Ziehregeln. Der Worker
    -- zieht erst, wenn alle offline sind, und bucht dabei keinen Einsatz.
    if spiel.kartengeber_id is not null
        or greatest(letzte_aktivitaet,spiel.aktualisiert_am) > clock_timestamp()-interval '60 seconds'
        or jsonb_typeof(status->'gleichstandSpieler') is distinct from 'array' then
      return jsonb_build_object('erfolg',false);
    end if;
    select array_agg(value::uuid order by n) into kandidaten
      from jsonb_array_elements_text(status->'gleichstandSpieler') with ordinality x(value,n);
    if coalesce(cardinality(kandidaten),0) not between 2 and 4 or not kandidaten<@sitze
        or (select count(distinct s) from unnest(kandidaten) s)<>cardinality(kandidaten) then
      return jsonb_build_object('erfolg',false);
    end if;
    select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
    select max((deck[n]->>'rang')::integer) into hoechster from generate_subscripts(kandidaten,1) n;
    select jsonb_agg(jsonb_build_object('spielerId',kandidaten[n],'karte',deck[n]) order by n),
           array_agg(kandidaten[n] order by n) filter (where (deck[n]->>'rang')::integer=hoechster)
      into ziehungen,gleichstand from generate_subscripts(kandidaten,1) n;
    update public.charwali_spiele
      set phase=case when cardinality(gleichstand)=1 then 'neuerGeber' else 'bereit' end,
          kartengeber_id=case when cardinality(gleichstand)=1 then gleichstand[1] end,
          aktualisiert_am=clock_timestamp(),
          spielstatus=status || jsonb_build_object('ziehungen',ziehungen,
            'gleichstandSpieler',case when cardinality(gleichstand)=1 then '{}'::uuid[] else gleichstand end,
            'revision',coalesce((status->>'revision')::bigint,0)+1)
      where id=spiel.id;
    return jsonb_build_object('erfolg',true);
  end if;

  if not coalesce(spiel.kartengeber_id=any(sitze),false) then
    return jsonb_build_object('erfolg',false);
  end if;

  select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
  if cardinality(deck) is distinct from 52 then
    raise exception 'Die Verteilung erfordert ein vollständiges Kartendeck.';
  end if;
  select jsonb_agg(jsonb_build_object('spieler_id',s.spieler_id,'karten',
    (select jsonb_agg(deck[n] order by n) from generate_subscripts(deck,1) n
     where (array_position(sitze,spiel.kartengeber_id)+n-1)%4+1=s.sitz)))
    into haende from unnest(sitze) with ordinality s(spieler_id,sitz);
  if p_automatisch or exists(select from public.charwali_sitzplaetze
      where tisch_id=p_tisch_id and computer) then
    -- Computer haben kein Auth-Konto. Die manuelle Geberprüfung ist bei
    -- gemischten Tischen trotzdem bereits oben erfolgt.
    -- Der Worker hat keine Spieleridentität. Die vier Hände wurden hier
    -- aus dem Serverdeck für die unter Sperre geprüften Sitze erzeugt.
    insert into public.charwali_spieler_karten
      (tisch_id,spieler_id,karten,sortieren_fertig,aktualisiert_am)
    select p_tisch_id,h.spieler_id,h.karten,false,clock_timestamp()
      from jsonb_to_recordset(haende) as h(spieler_id uuid,karten jsonb);
    get diagnostics gespeicherte_haende = row_count;
    if gespeicherte_haende<>4 then
      raise exception 'Die automatische Verteilung erfordert vier gespeicherte Hände.';
    end if;
  else
    perform public.charwali_karten_austeilen(p_tisch_id,haende);
  end if;
  verteilstart := clock_timestamp() + interval '3 seconds';
  update public.charwali_spiele
    set phase='verteilen',
        sortier_start=verteilstart + interval '5.2 seconds',
        sortier_ende=verteilstart + interval '95.2 seconds',
        aktualisiert_am=clock_timestamp(),
        spielstatus=status || jsonb_build_object('fertigIds','[]'::jsonb,'verteilStart',verteilstart,
          'einsatzProSpieler',coalesce((status->>'einsatzProSpieler')::numeric,einsatz),
          'revision',coalesce((status->>'revision')::bigint,0)+1)
    where id=spiel.id;
  return jsonb_build_object('erfolg',true);
end
$$;

-- Tischsperre serialisiert Beitritt, Fristablauf und Einsatzbuchung.
create function public.charwali_autostart(z uuid) returns void language plpgsql
set search_path=pg_catalog,public,pg_temp as $$
declare g public.charwali_spiele%rowtype; n int; p int; frist timestamptz; geber uuid;
begin
  perform from public.charwali_tische where id=z and not wartung and not automatisch_inaktiv for update;
  if not found then return; end if;
  perform from public.charwali_sitzplaetze where tisch_id=z order by platz_nummer for update;
  select count(*) into n from public.charwali_sitzplaetze where tisch_id=z and not computer and spieler_id is not null;
  if n=0 then return; end if;
  insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,spielstatus)
    values(z,'bereit',0,'{"revision":0,"topf":0}') on conflict(tisch_id) do nothing;
  select * into strict g from public.charwali_spiele where tisch_id=z for update;
  if g.phase not in ('bereit','warten') or not public.charwali_tisch_freigebbar(g.phase,g.spielstatus)
    or g.spielstatus ? 'ersatzSitze' or coalesce(g.spielstatus->'rueckmeldungen','{}')<>'{}' then return; end if;
  if exists(select from public.charwali_sitzplaetze where tisch_id=z and not computer and spieler_id is not null
      and (not bereit or status<>'besetzt' or coalesce(zuletzt_aktiv,'-infinity')<=clock_timestamp()-interval '30 seconds')) then return; end if;
  if n<4 and g.spielstatus ? 'startRest' then return; end if;
  frist:=(g.spielstatus->>'startBis')::timestamptz;
  if n<4 and frist is null then
    update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object('startBis',clock_timestamp()+interval '30 seconds') where id=g.id;
    return;
  end if;
  if n<4 and frist>clock_timestamp() then return; end if;
  if public.charwali_tisch_reserviert(z,clock_timestamp())>0 then return; end if;
  for p in select platz_nummer from public.charwali_sitzplaetze where tisch_id=z and spieler_id is null order by platz_nummer loop
    perform public.charwali_computer_erstellen(z,p);
  end loop;
  select spieler_id into geber from public.charwali_sitzplaetze where tisch_id=z and spieler_id=g.kartengeber_id;
  perform public.charwali_computer_hand_starten(z,geber);
  -- Bei Gleichstand erneut nur zwischen den Spielern mit dem höchsten Kartenwert ziehen.
  -- Die vorhandene Hand und die Einsatzbuchung bleiben dabei dieselben.
  if geber is null then
    for versuch in 1..16 loop
      perform public.charwali_computer_ziehen(z);
      exit when exists(select from public.charwali_spiele where tisch_id=z and phase='neuerGeber');
    end loop;
  end if;
  if exists(select from public.charwali_spiele where tisch_id=z and phase='neuerGeber') then
    if (public.charwali_gebuchte_hand_fortsetzen(z,null,true)->>'erfolg') is distinct from 'true' then
      raise exception 'Start abgebrochen. Die Verteilung konnte nicht geprüft werden.';
    end if;
  end if;
end $$;
revoke all on function public.charwali_autostart(uuid) from public,anon,authenticated,service_role;

create function public.charwali_startuhr_leeren() returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
  if not exists(select from public.charwali_sitzplaetze where tisch_id=old.tisch_id and spieler_id is not null and not computer) then
    update public.charwali_spiele set spielstatus=spielstatus-'startBis'-'startRest'-'startPauseGenutzt' where tisch_id=old.tisch_id and spielstatus ?| array['startBis','startRest'];
  end if;
  return new;
end $$;
revoke all on function public.charwali_startuhr_leeren() from public,anon,authenticated;
create trigger charwali_startuhr_leeren after update of spieler_id on public.charwali_sitzplaetze
 for each row when(old.spieler_id is not null and new.spieler_id is null) execute function public.charwali_startuhr_leeren();

create function public.charwali_computer_tick(p_tisch uuid)
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare spiel public.charwali_spiele%rowtype;
begin
  perform from public.charwali_tische where id=p_tisch and not wartung and not automatisch_inaktiv for update skip locked;
  if not found then return; end if;
  if public.charwali_sucht(p_tisch) then return; end if;
  update public.charwali_sitzplaetze set spieler_name='Computer '||platz_nummer
    where tisch_id=p_tisch and computer and spieler_name='Ersatz gesucht';

  select * into spiel from public.charwali_spiele where tisch_id=p_tisch for update;
  if not found or public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus) then
    if not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch and not computer and spieler_id is not null) then
      if exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch and computer) then perform public.charwali_computer_tisch_leeren(p_tisch); end if;
      return;
    end if;
    perform public.charwali_autostart(p_tisch);
  elsif spiel.phase='bereit' and spiel.spielstatus->>'einsatzGebucht'='true'
      and spiel.spielstatus->'gleichstandSpieler'<>'[]'::jsonb
      and spiel.aktualisiert_am<=clock_timestamp()-interval '3 seconds' then
    perform public.charwali_computer_ziehen(p_tisch);
  elsif spiel.phase='neuerGeber' then
    perform public.charwali_gebuchte_hand_fortsetzen(p_tisch,null,true);
  elsif spiel.phase='verteilen' then
    perform public.charwali_tisch_sortierung(p_tisch,'computer','{}');
  elsif spiel.phase='runde' and exists(select from public.charwali_sitzplaetze s where s.tisch_id=p_tisch
      and s.computer and s.spieler_id=(spiel.spielstatus->'aufdeckReihenfolge'->>((spiel.spielstatus->>'aufdeckPosition')::integer))::uuid) then
    perform public.charwali_aufdecken(p_tisch,null,true);
  end if;
end
$$;

alter function public.charwali_fristen_abarbeiten() rename to charwali_fristen_vor_computer;
create function public.charwali_fristen_abarbeiten()
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare tisch uuid;
begin
  perform public.charwali_fristen_vor_computer();
  for tisch in select t.id from public.charwali_tische t where not wartung and not automatisch_inaktiv
    and exists(select from public.charwali_sitzplaetze where tisch_id=t.id and spieler_id is not null)
    order by t.id for update of t skip locked
  loop
    begin
      perform public.charwali_computer_tick(tisch);
    exception when others then
      raise warning 'Computerersatz an Tisch %: %',tisch,sqlerrm;
    end;
  end loop;
end
$$;

-- Spieleraktionen: alte RPC unverändert für normale Tische und alle
-- unveränderten Aktionen. Ausschließlich der eigene Mensch darf austreten.
alter function public.charwali_spiel_aktion(uuid,bigint,text,jsonb) rename to charwali_spiel_aktion_vor_computer;
create function public.charwali_spiel_aktion(p_tisch_id uuid,p_revision bigint,p_aktion text,p_argumente jsonb)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare spiel public.charwali_spiele%rowtype; konto uuid:=auth.uid(); gemischt boolean; geber uuid;
  stimmen jsonb; einsatz integer; antwort jsonb; rest numeric; startzeit timestamptz;
begin
  perform from public.charwali_tische where id=p_tisch_id for update;
  if public.charwali_sucht(p_tisch_id) and p_aktion not in ('verlassen','computer_pruefen','suche_pause','suche_fortsetzen') then
    return jsonb_build_object('erfolg',false,'meldung','Ersatz gesucht – bitte kurz warten.');
  end if;
  if p_aktion not in ('suche_pause','suche_fortsetzen','start_pause','start_fortsetzen','verlassen','computer_pruefen','weiterspielen','ziehen','starten','verteilen') then
    return public.charwali_spiel_aktion_vor_computer(p_tisch_id,p_revision,p_aktion,p_argumente);
  end if;
  if konto is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  select t.einsatz into einsatz from public.charwali_tische t where t.id=p_tisch_id and not wartung and not automatisch_inaktiv for update;
  if not found then raise exception 'Dieser Tisch ist nicht verfügbar.'; end if;
  if not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and spieler_id=konto and not computer) then
    raise insufficient_privilege using message='Du sitzt nicht an diesem Tisch.';
  end if;
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch_id for update;
  gemischt := exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and computer);
  if p_aktion in ('start_pause','start_fortsetzen','suche_pause','suche_fortsetzen') then
    -- Die Tischsperre schützt auch vor gleichzeitigem viertem Beitritt.
    if konto is distinct from (select s.spieler_id from public.charwali_sitzplaetze s
        where s.tisch_id=p_tisch_id and not s.computer and s.spieler_id is not null
        order by s.eintrittsnummer nulls last,s.platz_nummer limit 1) then
      raise insufficient_privilege using message='Nur der erste Mensch am Tisch darf die Wartezeit steuern.';
    end if;
    if (p_aktion='suche_pause' and spiel.spielstatus ? 'suchPauseGenutzt')
       or (p_aktion='start_pause' and spiel.spielstatus ? 'startPauseGenutzt') then
      return jsonb_build_object('erfolg',false,'meldung','Diese Wartezeit wurde bereits pausiert.');
    end if;
    if p_aktion in ('suche_pause','suche_fortsetzen') then
      if p_revision is distinct from (spiel.spielstatus->>'revision')::bigint or not public.charwali_sucht(p_tisch_id) then
        return jsonb_build_object('erfolg',false,'meldung','Die Suche hat sich geändert.');
      end if;
      perform public.charwali_suchuhr(p_tisch_id,p_aktion='suche_pause');
      return jsonb_build_object('erfolg',true);
    end if;
    if spiel.id is null or spiel.phase not in ('bereit','warten')
       or not public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus)
       or p_revision is distinct from (spiel.spielstatus->>'revision')::bigint
       or (select count(*) from public.charwali_sitzplaetze where tisch_id=p_tisch_id and not computer and spieler_id is not null)>=4 then
      return jsonb_build_object('erfolg',false,'meldung','Die Wartezeit hat sich geändert.');
    end if;
    if p_aktion='start_pause' then
      rest:=extract(epoch from ((spiel.spielstatus->>'startBis')::timestamptz-clock_timestamp()));
      if rest is null or rest<=0 then return jsonb_build_object('erfolg',false); end if;
      update public.charwali_spiele set spielstatus=(spielstatus-'startBis')||
        jsonb_build_object('startPauseGenutzt',true,'startRest',rest,'revision',coalesce(p_revision,0)+1) where id=spiel.id;
    else
      rest:=(spiel.spielstatus->>'startRest')::numeric;
      if rest is null or rest<=0 then return jsonb_build_object('erfolg',false); end if;
      startzeit:=clock_timestamp()+rest*interval '1 second';
      update public.charwali_spiele set spielstatus=(spielstatus-'startRest')||
        jsonb_build_object('startBis',startzeit,'revision',coalesce(p_revision,0)+1) where id=spiel.id;
      update public.charwali_tischeinladungen set endet_am=startzeit
        where tisch_id=p_tisch_id and endet_am>startzeit;
    end if;
    return jsonb_build_object('erfolg',true);
  end if;
  if p_aktion in ('ziehen','starten','verteilen') and spiel.phase in ('bereit','warten') and not spiel.spielstatus ? 'handId' then
    perform public.charwali_autostart(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  end if;
  if p_aktion='computer_pruefen' then
    perform public.charwali_computer_tick(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  end if;
  if p_aktion='weiterspielen' and spiel.phase in ('bereit','warten') and not spiel.spielstatus ? 'handId' then
    if p_revision is distinct from (spiel.spielstatus->>'revision')::bigint then
      return jsonb_build_object('erfolg',false,'meldung','Bitte den aktuellen Tisch prüfen.');
    end if;
    update public.charwali_sitzplaetze set bereit=true where tisch_id=p_tisch_id and spieler_id=konto;
    perform public.charwali_autostart(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  end if;
  if p_aktion='verlassen' and (gemischt or spiel.spielstatus ? 'handId')
      and (select count(spieler_id) from public.charwali_sitzplaetze where tisch_id=p_tisch_id)=4 then
    return public.charwali_computer_uebernehmen(p_tisch_id,konto,p_revision);
  end if;
  if not gemischt or (p_aktion='verteilen' and spiel.phase='neuerGeber') or p_aktion='verlassen' then
    return public.charwali_spiel_aktion_vor_computer(p_tisch_id,p_revision,p_aktion,p_argumente);
  end if;
  if p_aktion='weiterspielen' then
    if spiel.phase not in ('auswertung','vierling','fertig') or spiel.spielstatus->>'topf' is distinct from '0'
       or p_argumente->>'handId' is distinct from spiel.spielstatus->>'handId'
       or coalesce(spiel.spielstatus->'rueckmeldungen','{}')<>'{}' or spiel.spielstatus ? 'ersatzSitze' then
      raise exception 'Diese Hand kann nicht fortgesetzt werden.';
    end if;
    if not exists(select from public.spielstaende g where g.id=konto and
      case when g.spielstand->>'token' ~ '^[0-9]+$' then (g.spielstand->>'token')::numeric>=einsatz else false end) then
      raise exception 'Du hast nicht genug Token für den Einsatz.';
    end if;
    stimmen:=coalesce(spiel.spielstatus->'weiterIds','[]');
    if not stimmen ? konto::text then stimmen:=stimmen||jsonb_build_array(konto); end if;
    update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object('weiterIds',stimmen,
      'revision',(spielstatus->>'revision')::bigint+1) where id=spiel.id;
    if not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and not computer and
        (spieler_id is null or not stimmen ? spieler_id::text)) then
      geber:=case when spiel.phase='vierling' then spiel.kartengeber_id else (spiel.spielstatus->'rundeErgebnisse'->-1->>'gewinnerId')::uuid end;
      perform public.charwali_computer_hand_starten(p_tisch_id,geber);
      if geber is null then perform public.charwali_computer_ziehen(p_tisch_id); end if;
    end if;
    return jsonb_build_object('erfolg',true);
  end if;
  if p_revision is distinct from (spiel.spielstatus->>'revision')::bigint then
    return jsonb_build_object('erfolg',false,'meldung','Der Tisch wurde aktualisiert. Bitte versuche es erneut.');
  end if;
  if p_aktion='ziehen' and spiel.phase='bereit' and spiel.kartengeber_id is null
      and konto=(select spieler_id from public.charwali_sitzplaetze where tisch_id=p_tisch_id and not computer and spieler_id is not null
        order by eintrittsnummer,platz_nummer limit 1) then
    if spiel.spielstatus->>'einsatzGebucht' is distinct from 'true' then
      if exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and not bereit) then raise exception 'Alle vier Spieler müssen bereit sein.'; end if;
      perform public.charwali_computer_hand_starten(p_tisch_id,null);
    end if;
    perform public.charwali_computer_ziehen(p_tisch_id);
    return jsonb_build_object('erfolg',true);
  end if;
  if p_aktion in ('starten','verteilen') and spiel.phase='bereit' and spiel.kartengeber_id=konto
      and not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and not bereit) then
    perform public.charwali_computer_hand_starten(p_tisch_id,konto);
    if p_aktion='verteilen' then
      select public.charwali_gebuchte_hand_fortsetzen(p_tisch_id,(s.spielstatus->>'revision')::bigint,false)
        into antwort from public.charwali_spiele s where s.tisch_id=p_tisch_id;
      if antwort->>'erfolg' is distinct from 'true' then raise exception 'Die Karten konnten nicht verteilt werden.'; end if;
    end if;
    return jsonb_build_object('erfolg',true);
  end if;
  raise exception 'Diese Spielaktion ist noch nicht möglich.';
end
$$;

-- Ein neuer Mensch übernimmt ausschließlich nach der Abrechnung. Die
-- ursprüngliche Beitritts- und Guthabenprüfung läuft danach unverändert.
create function public.charwali_computer_platz_freigeben(p_tisch uuid)
returns uuid language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare spiel public.charwali_spiele%rowtype; bot uuid; geber uuid;
begin
  if auth.uid() is null or exists(select from public.charwali_sitzplaetze where spieler_id=auth.uid()) then return null; end if;
  perform from public.charwali_tische where id=p_tisch and not wartung and not automatisch_inaktiv for update;
  if not found then return null; end if;
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch for update;
  if not exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch and computer)
     or exists(select from public.charwali_sitzplaetze where tisch_id=p_tisch and spieler_id is null) then return null; end if;
  if not public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus)
      or coalesce(spiel.spielstatus->'rueckmeldungen','{}')<>'{}' or spiel.spielstatus ? 'ersatzSitze' then
    raise exception 'Der Computerplatz kann nach Abschluss des laufenden Spiels übernommen werden.';
  end if;
  if not exists (select from public.spielstaende g join public.charwali_profile p on p.id=g.id
      join public.charwali_tische t on t.id=p_tisch where g.id=auth.uid()
        and case when g.spielstand->>'token' ~ '^[0-9]+$'
          then (g.spielstand->>'token')::numeric>=t.einsatz else false end) then
    raise exception 'Dein Guthaben reicht für den nächsten Einsatz an diesem Tisch nicht aus.';
  end if;
  select spieler_id into bot from public.charwali_sitzplaetze where tisch_id=p_tisch and computer order by platz_nummer limit 1 for update;
  geber:=case when spiel.phase in ('auswertung','fertig') then (spiel.spielstatus->'rundeErgebnisse'->-1->>'gewinnerId')::uuid
    else spiel.kartengeber_id end;
  perform public.charwali_computer_neue_runde(p_tisch,case when geber=bot then null else geber end);
  update public.charwali_sitzplaetze set spieler_id=null,spieler_name=null,bereit=false,status='frei',zuletzt_aktiv=null
    where tisch_id=p_tisch and spieler_id=bot;
  update public.charwali_computerspieler set beendet_am=clock_timestamp() where id=bot;
  return case when geber=bot then bot end;
end
$$;

create function public.charwali_ersatz_sofort(ziel uuid)
returns table(tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare
 k uuid:=auth.uid(); b uuid; n text; a jsonb; f text; g public.charwali_spiele%rowtype;
begin
 perform public.charwali_sitzkonto_sperren(ziel);
 if not charwali_konto.ist_aktiv() or exists(select from public.charwali_sitzplaetze s where s.spieler_id=k)
 then raise exception 'Kein freies Spielerkonto.'; end if;
 perform public.charwali_suchuhr(ziel,false);
 select * into strict g from public.charwali_spiele x where x.tisch_id=ziel for update;
 a:=g.spielstatus;
 if exists(select from public.charwali_computerspieler c where c.tisch_id=ziel and c.vorgaenger=k
    and (c.hand=(a->>'handId')::uuid or c.suche_bis>clock_timestamp())) then
    raise exception 'Kein Wiedereinstieg in dieselbe Hand.'; end if;
 select p.spieler_name into n from public.charwali_profile p join public.spielstaende v on v.id=p.id
 join public.charwali_tische t on t.id=ziel where p.id=k and not t.wartung and not t.automatisch_inaktiv
 and t.gruppenplatz is not null and (v.spielstand->>'token')::numeric>=t.einsatz;
 if nullif(trim(n),'') is null then raise exception 'Guthaben oder Profil fehlt.'; end if;
 select c.id into b from public.charwali_computerspieler c join public.charwali_sitzplaetze s on s.spieler_id=c.id
 where c.tisch_id=ziel and c.beendet_am is null and c.suche_bis>clock_timestamp()
 order by c.suche_bis,c.platz limit 1 for update;
 if b is null then raise exception 'Suche beendet.'; end if;
 update public.charwali_sitzplaetze s set spieler_id=k,spieler_name=n,zuletzt_aktiv=clock_timestamp(),
   bereit=a ? 'handId' where s.tisch_id=ziel and s.spieler_id=b;
 update public.charwali_spieler_karten x set spieler_id=k where x.tisch_id=ziel and x.spieler_id=b;
 update public.charwali_computerspieler set beendet_am=clock_timestamp(),suche_bis=null where id=b;
 foreach f in array array['aufdeckReihenfolge','gleichstandSpieler','fertigIds','ziehungen','aktuelleAufdeckungen'] loop
   if a ? f then a:=jsonb_set(a,array[f],replace((a->f)::text,b::text,k::text)::jsonb); end if;
 end loop;
 update public.charwali_spiele set kartengeber_id=case when kartengeber_id=b then k else kartengeber_id end,
 spielstatus=a||jsonb_build_object('revision',(a->>'revision')::bigint+1,
 'spielerNamen',(coalesce(a->'spielerNamen','{}')-b::text)||jsonb_build_object(k,n)) where id=g.id;
 return query select s.tisch_id,t.tisch_nummer,s.platz_nummer,s.spieler_name from public.charwali_sitzplaetze s
 join public.charwali_tische t on t.id=s.tisch_id where s.tisch_id=ziel and s.spieler_id=k;
end $$;
revoke all on function public.charwali_ersatz_sofort(uuid) from public,anon;
grant execute on function public.charwali_ersatz_sofort(uuid) to authenticated;

alter function public.charwali_tisch_beitreten(integer) rename to charwali_tisch_beitreten_vor_computer;
create function public.charwali_tisch_beitreten(p_tisch_nummer integer)
returns table(tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare ziel uuid; geberbot uuid;
begin
  select id into ziel from public.charwali_tische t where t.tisch_nummer=p_tisch_nummer for update;
  if public.charwali_sucht(ziel) then
    return query select * from public.charwali_ersatz_sofort(ziel);
    return;
  end if;
  if not exists(select from public.spielstaende v join public.charwali_tische t on t.id=ziel where v.id=auth.uid() and (v.spielstand->>'token')::numeric>=t.einsatz) then
    raise exception 'Dein Guthaben reicht für diesen Tisch nicht aus.';
  end if;
  geberbot:=public.charwali_computer_platz_freigeben(ziel);
  return query select * from public.charwali_tisch_beitreten_vor_computer(p_tisch_nummer);
  if geberbot is not null then update public.charwali_spiele set kartengeber_id=auth.uid() where charwali_spiele.tisch_id=ziel; end if;
  update public.charwali_sitzplaetze s set bereit=true where s.tisch_id=ziel and s.spieler_id=auth.uid();
  perform public.charwali_autostart(ziel);
end
$$;

-- Ein neuer Einladungscode verlängert die gemeinsame Startfrist nicht.
create function public.charwali_einladung_frist() returns trigger language plpgsql
set search_path=pg_catalog,public,pg_temp as $$
begin
  new.endet_am:=least(new.endet_am,clock_timestamp()+interval '30 seconds',
    (select (spielstatus->>'startBis')::timestamptz from public.charwali_spiele where tisch_id=new.tisch_id));
  if new.endet_am<=clock_timestamp() then raise exception 'Die Startfrist ist abgelaufen.'; end if;
  return new;
end $$;
revoke all on function public.charwali_einladung_frist() from public,anon,authenticated;
create trigger charwali_einladung_frist before insert on public.charwali_tischeinladungen
 for each row execute function public.charwali_einladung_frist();

alter function public.charwali_tischeinladung_beitreten(uuid) rename to charwali_einladung_vor_start;
revoke all on function public.charwali_einladung_vor_start(uuid) from public,anon,authenticated;
create function public.charwali_tischeinladung_beitreten(p_code uuid)
returns table(tisch_id uuid,tisch_nummer integer,platz_nummer integer,spieler_name text)
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
<<eintritt>>
declare ziel uuid;
begin
  for tisch_id,tisch_nummer,platz_nummer,spieler_name in select * from public.charwali_einladung_vor_start(p_code) loop
    ziel:=tisch_id;
    if not exists(select from public.spielstaende v join public.charwali_tische t on t.id=ziel
      where v.id=auth.uid() and (v.spielstand->>'token')::numeric>=t.einsatz) then raise exception 'Guthaben reicht nicht.'; end if;
    update public.charwali_sitzplaetze s set bereit=true where s.tisch_id=ziel and s.spieler_id=auth.uid();
    perform public.charwali_autostart(tisch_id);
    return next;
  end loop;
end $$;
revoke all on function public.charwali_tischeinladung_beitreten(uuid) from public,anon;
grant execute on function public.charwali_tischeinladung_beitreten(uuid) to authenticated;

-- Botplätze in der Lobby kennzeichnen, ohne Konto-IDs zu veröffentlichen.
create or replace function public.charwali_lobby_tische()
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce(jsonb_agg(to_jsonb(b) || jsonb_build_object(
    'id',t.id,'tisch_nummer',t.tisch_nummer,'einsatz',t.einsatz,'gruppenplatz',t.gruppenplatz,
    'wartung',t.wartung,'vollstaendig_frei',not t.wartung and b.besetzt=0 and b.reserviert=0
      and public.charwali_tisch_vollstaendig_frei(t.id,b.serverzeit),'eigener_sitz',exists (select from public.charwali_sitzplaetze s
      where s.tisch_id=t.id and s.spieler_id=auth.uid()),
    'suche_bis',(select max(c.suche_bis) from public.charwali_computerspieler c join public.charwali_sitzplaetze s on s.spieler_id=c.id where c.tisch_id=t.id and c.suche_bis>clock_timestamp()),
    'computerplaetze',(select count(*) from public.charwali_sitzplaetze s where s.tisch_id=t.id and s.computer))
    order by t.einsatz,t.gruppenplatz),'[]'::jsonb)
  from public.charwali_tischbelegung() b join public.charwali_tische t on t.id=b.tisch_id
  where t.gruppenplatz is not null
$$;

revoke all on function public.charwali_computer_sitzmarkierung(),public.charwali_computer_kartenmarkierung(),
  public.charwali_computer_guthaben(uuid,integer),public.charwali_computer_erstellen(uuid,integer),
  public.charwali_computer_neue_runde(uuid,uuid),public.charwali_computer_tisch_leeren(uuid),
  public.charwali_computer_uebernehmen(uuid,uuid,bigint),public.charwali_computer_hand_starten(uuid,uuid),
  public.charwali_computer_ziehen(uuid),public.charwali_computer_tick(uuid),public.charwali_fristen_vor_computer(),
  public.charwali_fristen_abarbeiten(),public.charwali_computer_platz_freigeben(uuid),
  public.charwali_spiel_aktion_vor_computer(uuid,bigint,text,jsonb),public.charwali_tisch_beitreten_vor_computer(integer)
  from public, anon, authenticated, service_role;
revoke all on function public.charwali_spiel_aktion(uuid,bigint,text,jsonb),public.charwali_tisch_beitreten(integer)
  from public, anon;
grant execute on function public.charwali_spiel_aktion(uuid,bigint,text,jsonb),public.charwali_tisch_beitreten(integer) to authenticated;
-- Aktuelle Belegung und abgeschlossene Online-Spiele getrennt zählen.
create table public.charwali_spielbilanz(
 hand_id uuid primary key, menschen smallint not null, computer smallint not null,
 abgeschlossen_am timestamptz not null default clock_timestamp());
alter table public.charwali_spielbilanz enable row level security;
revoke all on public.charwali_spielbilanz from public,anon,authenticated;
create function public.charwali_spielbilanz_erfassen() returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
 if new.phase in ('auswertung','vierling','fertig') and new.spielstatus->>'topf'='0'
    and new.spielstatus->>'handId' is not null then
   insert into public.charwali_spielbilanz(hand_id,menschen,computer)
   select (new.spielstatus->>'handId')::uuid,count(*) filter(where not computer),count(*) filter(where computer)
   from public.charwali_sitzplaetze where tisch_id=new.tisch_id and spieler_id is not null
   having count(*)=4 on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function public.charwali_spielbilanz_erfassen() from public,anon,authenticated;
create trigger charwali_spielbilanz_erfassen after update on public.charwali_spiele
for each row when(old.phase is distinct from new.phase) execute function public.charwali_spielbilanz_erfassen();
create function public.charwali_spielstatistik() returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
 if public.charwali_ist_administrator() is not true then raise insufficient_privilege; end if;
 return jsonb_build_object(
 'menschen',(select count(distinct spieler_id) from public.charwali_sitzplaetze where not computer and zuletzt_aktiv>now()-interval '30 seconds'),
 'computer',(select count(*) from public.charwali_sitzplaetze where computer and spieler_id is not null),
 'laufend',(select count(*) from public.charwali_spiele where spielstatus->>'einsatzGebucht'='true' and phase not in ('auswertung','vierling','fertig')),
 'gesamt',(select count(*) from public.charwali_spielbilanz),
 'rein',(select count(*) from public.charwali_spielbilanz where computer=0),
 'gemischt',(select count(*) from public.charwali_spielbilanz where computer>0));
end $$;
revoke all on function public.charwali_spielstatistik() from public,anon;
grant execute on function public.charwali_spielstatistik() to authenticated;
notify pgrst, 'reload schema';
commit;
