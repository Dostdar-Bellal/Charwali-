begin;

create table public.charwali_trainingsraeume (
  id uuid primary key default gen_random_uuid(),
  menschen integer not null check (menschen between 1 and 3),
  phase text not null default 'trainingWarten',
  kartengeber_id uuid,
  sortier_start timestamptz,
  sortier_ende timestamptz,
  automatisch_ab timestamptz,
  spielstatus jsonb not null default '{"revision":0}'
);

create table public.charwali_trainingssitze (
  raum_id uuid not null references public.charwali_trainingsraeume on delete cascade,
  platz integer not null check (platz between 1 and 4),
  sitz_id uuid not null,
  konto_id uuid,
  aktiv boolean not null default true,
  karten jsonb,
  entwurf jsonb not null default '[[],[],[],[]]',
  packs jsonb,
  primary key (raum_id, platz),
  unique (raum_id, sitz_id),
  check (konto_id is null or konto_id = sitz_id)
);

create unique index charwali_training_ein_raum_pro_konto
  on public.charwali_trainingssitze (konto_id) where aktiv and konto_id is not null;

create table public.charwali_trainingsgewinne (
  hand_id uuid not null,
  runde integer not null check (runde between 1 and 4),
  konto_id uuid not null,
  token integer not null check (token between 0 and 2),
  gebucht_am timestamptz not null,
  primary key (hand_id, runde)
);

create index charwali_training_gewinne_zeit
  on public.charwali_trainingsgewinne (konto_id, gebucht_am) where token > 0;

alter table public.charwali_trainingsraeume enable row level security;
alter table public.charwali_trainingssitze enable row level security;
alter table public.charwali_trainingsgewinne enable row level security;
revoke all on public.charwali_trainingsraeume, public.charwali_trainingssitze,
  public.charwali_trainingsgewinne from public, anon, authenticated, service_role;

-- Auflösen und Prüfen der Karten-IDs gilt gleichermaßen für Entwürfe und fertige Packs.
create function public.charwali_training_packs(p_hand jsonb, p_ids jsonb, p_fertig boolean)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  ergebnis jsonb := '[]';
  pack jsonb;
  ids jsonb;
  karte jsonb;
  karten_id text;
  benutzt text[] := '{}';
  vorher integer[] := array[8];
  wert integer[];
begin
  if jsonb_typeof(p_ids) is distinct from 'array' or jsonb_array_length(p_ids) <> 4 then
    raise exception 'Es werden vier Packs benötigt.';
  end if;
  for i in 0..3 loop
    ids := p_ids->i;
    if jsonb_typeof(ids) is distinct from 'array' or jsonb_array_length(ids) > (case when i = 0 then 4 else 3 end) then
      raise exception 'Ungültige Packgröße.';
    end if;
    pack := '[]';
    for karten_id in select value from jsonb_array_elements_text(ids) loop
      select k into karte from jsonb_array_elements(p_hand) k where k->>'id' = karten_id;
      if not found or karten_id = any(benutzt) then
        raise exception 'Das Pack enthält eine fremde oder doppelte Karte.';
      end if;
      benutzt := array_append(benutzt, karten_id);
      pack := pack || jsonb_build_array(karte);
    end loop;
    wert := public.charwali_pack_wert(pack);
    if (p_fertig and (wert[1] = 0 or vorher < wert))
       or (jsonb_array_length(pack) = 4 and wert[1] <> 7) then
      raise exception 'Die Packs müssen gültig und nach Stärke sortiert sein.';
    end if;
    vorher := wert;
    ergebnis := ergebnis || jsonb_build_array(pack);
  end loop;
  return ergebnis;
end
$$;

-- Die Sortierung erhält alle bereits gültigen Gruppen. Freie Plätze werden
-- aus der eigenen Hand ergänzt. Bei Bedarf werden die Gruppen neu angeordnet.
create function public.charwali_training_autopacks(p_hand jsonb, p_entwurf jsonb)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  rest jsonb;
  gruppen jsonb := '[]';
  pack jsonb;
  zusatz jsonb;
  bedarf integer;
begin
  select coalesce(jsonb_agg(k order by (k->>'rang')::int desc, k->>'id'), '[]')
    into rest from jsonb_array_elements(p_hand) k
    where not exists (select from jsonb_array_elements(p_entwurf) p, jsonb_array_elements(p) e
                      where e->>'id' = k->>'id');

  if p_entwurf = '[[],[],[],[]]'::jsonb then
    select jsonb_agg(k order by k->>'id') into pack
    from jsonb_array_elements(rest) k
    group by (k->>'rang')::int having count(*) = 4
    order by (k->>'rang')::int desc limit 1;
    if pack is not null then
      p_entwurf := jsonb_set(p_entwurf, '{0}', pack);
      select jsonb_agg(k) into rest from jsonb_array_elements(rest) k where not pack @> jsonb_build_array(k);
    end if;
  end if;

  -- Zuerst begonnene Packs vervollständigen. Je Pack die stärkste Ergänzung
  -- aus den noch freien Karten wählen (maximal 286 Dreierkombinationen).
  for pack in select g from jsonb_array_elements(p_entwurf) with ordinality as x(g,n)
              order by jsonb_array_length(g) desc, n loop
    bedarf := 3 - jsonb_array_length(pack);
    if bedarf > 0 then
      with recursive auswahl(karten, letzte, anzahl) as (
        select '[]'::jsonb, 0::bigint, 0
        union all
        select a.karten || jsonb_build_array(k), n, a.anzahl + 1
        from auswahl a
        cross join jsonb_array_elements(rest) with ordinality as r(k,n)
        where n > a.letzte and a.anzahl < bedarf
      )
      select karten into strict zusatz from auswahl where anzahl = bedarf
      order by public.charwali_pack_wert(pack || karten) desc, karten limit 1;
      pack := pack || zusatz;
      select coalesce(jsonb_agg(k), '[]') into rest from jsonb_array_elements(rest) k
      where not zusatz @> jsonb_build_array(k);
    end if;
    gruppen := gruppen || jsonb_build_array(pack);
  end loop;
  return (select jsonb_agg(g order by public.charwali_pack_wert(g) desc, n)
          from jsonb_array_elements(gruppen) with ordinality as x(g,n));
end
$$;

create function public.charwali_training_buchen(p_hand uuid, p_runde integer, p_konto uuid, p_preis integer)
returns integer language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  zeit timestamptz;
  bestand jsonb;
  verfuegbar integer;
  gutschrift integer;
begin
  if p_konto is null then return 0; end if;
  -- Dieselbe Kontosperre wie beim normalen Spiel und beim Glücksrad.
  select spielstand into strict bestand from public.spielstaende where id = p_konto for update;
  zeit := clock_timestamp();
  select greatest(0, 10 - coalesce(sum(token), 0)) into verfuegbar
  from public.charwali_trainingsgewinne
  where konto_id = p_konto and token > 0 and gebucht_am > zeit - interval '24 hours';
  insert into public.charwali_trainingsgewinne (hand_id, runde, konto_id, token, gebucht_am)
  values (p_hand, p_runde, p_konto, least(p_preis, verfuegbar), zeit)
  on conflict (hand_id, runde) do nothing returning token into gutschrift;
  if not found then
    return (select token from public.charwali_trainingsgewinne where hand_id = p_hand and runde = p_runde);
  end if;
  if gutschrift > 0 then
    update public.spielstaende
      set spielstand = jsonb_set(bestand, '{token}', to_jsonb((bestand->>'token')::bigint + gutschrift), false),
          aktualisiert_am = zeit
      where id = p_konto;
  end if;
  return gutschrift;
end
$$;

create function public.charwali_training_reihenfolge(p_sitze uuid[], p_nach uuid)
returns uuid[] language sql immutable strict
set search_path = pg_catalog
as $$
  select array_agg(p_sitze[(array_position(p_sitze,p_nach)+n-1)%4+1] order by n)
  from generate_series(1,4) n
$$;

create function public.charwali_training(
  p_aktion text default 'status',
  p_raum uuid default null,
  p_anzahl integer default null,
  p_argumente jsonb default '{}'
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  konto uuid := auth.uid();
  raum public.charwali_trainingsraeume%rowtype;
  sitz public.charwali_trainingssitze%rowtype;
  ziel uuid;
  sitze uuid[];
  ziehen uuid[];
  naechste_ziehung uuid[];
  ziehungen jsonb;
  deck jsonb[];
  neue_packs jsonb;
  status jsonb;
  hand_id uuid;
  runde integer;
  position integer;
  am_zug uuid;
  gewinner uuid;
  verlierer uuid;
  siegerkonto uuid;
  siegerwert integer[];
  preis integer;
  netto integer;
  aufdeckungen jsonb;
  rest integer;
  stimmen jsonb;
  jetzt timestamptz;
  alte_revision bigint;
  geandert boolean := false;
  erstellter_raum boolean := false;
begin
  if konto is null then raise insufficient_privilege using message = 'Bitte zuerst anmelden.'; end if;
  if p_aktion is null or p_aktion not in
    ('status','erstellen','beitreten','entwurf','packs_speichern','aufdecken','verteilen','weiterspielen','verlassen') then
    raise exception 'Unbekannte Trainingsaktion.';
  end if;

  if p_aktion in ('erstellen','beitreten') then
    perform pg_advisory_xact_lock(hashtextextended('charwali-training:' || konto::text, 0));
    if not exists (
      select from public.spielstaende where id = konto and spielstand->>'token' ~ '^[0-9]+$'
    ) then
      raise exception 'Kein gültiges Token-Konto gefunden.';
    end if;
  end if;
  select raum_id into ziel from public.charwali_trainingssitze where konto_id = konto and aktiv;

  if ziel is null and p_aktion = 'erstellen' then
    if p_anzahl is null or p_anzahl not between 1 and 3 then raise exception 'Ungültige Spielerzahl.'; end if;
    insert into public.charwali_trainingsraeume (menschen) values (p_anzahl) returning id into ziel;
    erstellter_raum := true;
  elsif ziel is null and p_aktion = 'beitreten' then
    ziel := p_raum;
  elsif p_raum is not null and ziel is distinct from p_raum then
    raise exception 'Du bist diesem Trainingsraum nicht beigetreten.';
  end if;

  select greatest(0, 10 - coalesce(sum(token), 0)) into rest
  from public.charwali_trainingsgewinne
  where konto_id = konto and token > 0 and gebucht_am > clock_timestamp() - interval '24 hours';
  if ziel is null then
    if p_aktion <> 'status' then raise exception 'Trainingsraum fehlt.'; end if;
    return jsonb_build_object('erfolg',true,'raum',null,'rest',rest);
  end if;

  select * into raum from public.charwali_trainingsraeume where id = ziel for update;
  if not found then raise exception 'Trainingsraum nicht gefunden.'; end if;
  if not exists (select from public.charwali_trainingssitze where raum_id = ziel and konto_id = konto and aktiv) then
    if not erstellter_raum and (p_aktion <> 'beitreten' or raum.phase <> 'trainingWarten') then
      raise exception 'Dieser Trainingsraum ist nicht mehr offen.';
    end if;
    insert into public.charwali_trainingssitze (raum_id, platz, sitz_id, konto_id)
      select ziel, p, konto, konto from generate_series(1,raum.menschen) p
      where not exists (select from public.charwali_trainingssitze where raum_id = ziel and platz = p)
      order by p limit 1;
    if not found then raise exception 'Dieser Trainingsraum ist voll.'; end if;
    if erstellter_raum then
      insert into public.charwali_trainingssitze (raum_id, platz, sitz_id)
        select ziel, p, gen_random_uuid() from generate_series(raum.menschen+1, 4) p;
    end if;
  end if;

  jetzt := clock_timestamp();
  status := raum.spielstatus;
  alte_revision := (status->>'revision')::bigint;
  hand_id := (status->>'handId')::uuid;
  select array_agg(sitz_id order by platz) into sitze from public.charwali_trainingssitze where raum_id = ziel;
  select * into strict sitz from public.charwali_trainingssitze where raum_id = ziel and konto_id = konto;

  if p_aktion = 'verlassen' then
    if raum.phase not in ('trainingWarten','auswertung','vierling') then
      raise exception 'Das Training läuft noch.';
    end if;
    if raum.phase = 'trainingWarten' then
      delete from public.charwali_trainingssitze where raum_id = ziel and konto_id = konto;
    else
      update public.charwali_trainingssitze set aktiv = false where raum_id = ziel and konto_id = konto;
    end if;
    if not exists (select from public.charwali_trainingssitze where raum_id = ziel and aktiv and konto_id is not null) then
      delete from public.charwali_trainingsraeume where id = ziel;
    end if;
    return jsonb_build_object('erfolg',true,'raum',null,'rest',rest);
  end if;

  if p_aktion = 'weiterspielen' then
    if raum.phase not in ('auswertung','vierling') or hand_id::text is distinct from p_argumente->>'handId'
       or exists (select from public.charwali_trainingssitze where raum_id = ziel and not aktiv) then
      raise exception 'Diese Trainingshand kann nicht fortgesetzt werden.';
    end if;
    if jetzt < raum.automatisch_ab then raise exception 'Die Auswertung läuft noch.'; end if;
    stimmen := coalesce(status->'weiterIds','[]') || jsonb_build_array(konto);
    select jsonb_agg(distinct s) into stimmen from jsonb_array_elements(stimmen) s;
    status := status || jsonb_build_object('weiterIds',stimmen);
    geandert := true;
    if jsonb_array_length(stimmen) = raum.menschen then
      raum.phase := 'neuerGeber';
      raum.automatisch_ab := jetzt + interval '1 second';
      status := jsonb_build_object('handId',gen_random_uuid(),'runde',0,'einsatzProSpieler',0,
        'rundeErgebnisse','[]'::jsonb,'auszahlungen','[]'::jsonb);
    end if;
  end if;

  if raum.phase = 'trainingWarten' and cardinality(sitze) = 4 then
    -- Dasselbe Ziehen und Stechen nach Kartenrang wie am normalen Tisch.
    ziehen := sitze;
    loop
      select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
      select jsonb_agg(jsonb_build_object('spielerId',ziehen[n],'karte',deck[n]) order by n),
             array_agg(ziehen[n] order by n) filter (where (deck[n]->>'rang')::int = x.hoch)
        into ziehungen, naechste_ziehung
      from generate_subscripts(ziehen,1) n
      cross join (select max((deck[i]->>'rang')::int) hoch from generate_subscripts(ziehen,1) i) x;
      ziehen := naechste_ziehung;
      exit when cardinality(ziehen) = 1;
    end loop;
    raum.kartengeber_id := ziehen[1];
    raum.phase := 'neuerGeber';
    raum.automatisch_ab := jetzt + interval '5 seconds';
    status := jsonb_build_object('handId',gen_random_uuid(),'runde',0,'ziehungen',ziehungen,
      'einsatzProSpieler',0,'rundeErgebnisse','[]'::jsonb,'auszahlungen','[]'::jsonb);
    geandert := true;
  end if;

  if p_aktion = 'verteilen' and (raum.phase <> 'neuerGeber' or raum.kartengeber_id is distinct from konto) then
    raise exception 'Nur der Kartengeber darf die Karten verteilen.';
  end if;
  if raum.phase = 'neuerGeber' and (p_aktion = 'verteilen' or (
    jetzt >= raum.automatisch_ab and exists (select from public.charwali_trainingssitze
       where raum_id = ziel and sitz_id = raum.kartengeber_id and konto_id is null)
  )) then
    select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
    update public.charwali_trainingssitze s
      set karten = (select jsonb_agg(deck[n] order by n) from generate_subscripts(deck,1) n
                    where (array_position(sitze,raum.kartengeber_id)+n-1)%4+1 = s.platz),
          entwurf = '[[],[],[],[]]', packs = null
      where raum_id = ziel;
    update public.charwali_trainingssitze
      set packs = public.charwali_training_autopacks(karten, entwurf)
      where raum_id = ziel and konto_id is null;
    raum.phase := 'verteilen';
    raum.sortier_start := jetzt + interval '8.2 seconds';
    raum.sortier_ende := raum.sortier_start + interval '90 seconds';
    status := status || jsonb_build_object('verteilStart', jetzt + interval '3 seconds');
    geandert := true;
  end if;

  if raum.phase = 'verteilen' then
    if p_aktion in ('entwurf','packs_speichern') and jetzt < raum.sortier_ende then
      if hand_id::text is distinct from p_argumente->>'handId' or jetzt < raum.sortier_start then
        raise exception 'Diese Hand nimmt noch keine Packs an.';
      end if;
      if sitz.packs is null then
        neue_packs := public.charwali_training_packs(sitz.karten,p_argumente->'packs',p_aktion = 'packs_speichern');
        update public.charwali_trainingssitze
          set entwurf = neue_packs,
              packs = case when p_aktion = 'packs_speichern' then neue_packs end
          where raum_id = ziel and konto_id = konto;
        geandert := geandert or p_aktion = 'packs_speichern';
      end if;
    end if;

    if jetzt >= raum.sortier_ende then
      update public.charwali_trainingssitze s set packs = public.charwali_training_autopacks(s.karten,s.entwurf)
      where s.raum_id = ziel and s.packs is null;
    end if;
    if geandert or jetzt >= raum.sortier_ende then
      status := status || jsonb_build_object('fertigIds', (select coalesce(jsonb_agg(sitz_id), '[]')
        from public.charwali_trainingssitze where raum_id = ziel and packs is not null));
    end if;
    if jsonb_array_length(status->'fertigIds') = 4 then
      raum.phase := 'runde';
      raum.automatisch_ab := jetzt + interval '1 second';
      status := status || jsonb_build_object('aufdeckReihenfolge',public.charwali_training_reihenfolge(sitze,raum.kartengeber_id),
        'aufdeckPosition',0,'aktuelleAufdeckungen','[]'::jsonb);
      geandert := true;
    end if;
  elsif p_aktion in ('entwurf','packs_speichern') and hand_id::text is distinct from p_argumente->>'handId' then
    raise exception 'Diese Hand ist nicht mehr aktiv.';
  end if;

  if raum.phase = 'runde' then
    runde := (status->>'runde')::int;
    position := (status->>'aufdeckPosition')::int;
    am_zug := (status->'aufdeckReihenfolge'->>position)::uuid;
    if p_aktion = 'aufdecken' and (am_zug is distinct from konto or
       alte_revision::text is distinct from p_argumente->>'revision' or
       (position = 0 and jetzt < (status->>'rundeStartetAm')::timestamptz)) then
      raise exception 'Du bist noch nicht am Zug. Der Spielstand wird aktualisiert.';
    end if;
    if p_aktion = 'aufdecken' or (jetzt >= raum.automatisch_ab and exists (
      select from public.charwali_trainingssitze where raum_id = ziel and sitz_id = am_zug and konto_id is null
    )) then
      aufdeckungen := status->'aktuelleAufdeckungen' || jsonb_build_array(jsonb_build_object(
        'spielerId', am_zug, 'karten', (select packs->runde from public.charwali_trainingssitze
                                       where raum_id = ziel and sitz_id = am_zug)));
      status := status || jsonb_build_object('aktuelleAufdeckungen',aufdeckungen,'aufdeckPosition',position+1);
      raum.automatisch_ab := jetzt + interval '0.65 seconds';
      geandert := true;
      if position = 3 then
        select (a->>'spielerId')::uuid, public.charwali_pack_wert(a->'karten') into gewinner, siegerwert
        from jsonb_array_elements(aufdeckungen) with ordinality x(a,n)
        order by public.charwali_pack_wert(a->'karten') desc, n desc limit 1;
        select (a->>'spielerId')::uuid into verlierer from jsonb_array_elements(aufdeckungen) with ordinality x(a,n)
        order by public.charwali_pack_wert(a->'karten'), n desc limit 1;
        select konto_id into siegerkonto from public.charwali_trainingssitze where raum_id = ziel and sitz_id = gewinner;
        preis := case when runde = 0 and siegerwert[1] = 7 then 2 else 1 end;
        netto := public.charwali_training_buchen(hand_id, runde+1, siegerkonto, preis);
        status := status || jsonb_build_object('auszahlungen', status->'auszahlungen' || jsonb_build_array(
          jsonb_build_object('runde',runde+1,'gewinnerId',gewinner,'netto',netto)));
        if preis = 2 then
          raum.phase := 'vierling';
          raum.kartengeber_id := gewinner;
          raum.automatisch_ab := jetzt;
          status := status || jsonb_build_object('vierlingRang',siegerwert[2]);
        else
          status := status || jsonb_build_object('rundeErgebnisse',status->'rundeErgebnisse' || jsonb_build_array(
            jsonb_build_object('runde',runde+1,'gewinnerId',gewinner,'verliererId',verlierer,'packs',aufdeckungen)));
          if runde = 3 then
            raum.phase := 'auswertung';
            raum.kartengeber_id := gewinner;
            raum.automatisch_ab := jetzt + interval '5 seconds';
          else
            raum.automatisch_ab := jetzt + interval '3 seconds';
            status := status || jsonb_build_object('runde',runde+1,'rundeStartetAm',raum.automatisch_ab,
              'aufdeckReihenfolge',public.charwali_training_reihenfolge(sitze,gewinner),
              'aufdeckPosition',0,'aktuelleAufdeckungen','[]'::jsonb);
          end if;
        end if;
      end if;
    end if;
  elsif p_aktion = 'aufdecken' then
    raise exception 'Die Runde ist beendet.';
  end if;

  if geandert then
    raum.spielstatus := status || jsonb_build_object('revision',alte_revision+1);
    update public.charwali_trainingsraeume r
      set phase = raum.phase, kartengeber_id = raum.kartengeber_id,
          sortier_start = raum.sortier_start, sortier_ende = raum.sortier_ende,
          automatisch_ab = raum.automatisch_ab, spielstatus = raum.spielstatus
      where r.id = ziel;
  end if;

  select greatest(0, 10 - coalesce(sum(token), 0)) into rest
  from public.charwali_trainingsgewinne
  where konto_id = konto and token > 0 and gebucht_am > clock_timestamp() - interval '24 hours';
  return jsonb_build_object('erfolg',true,'raum',ziel,'menschen',raum.menschen,'rest',rest,
    'spiel',jsonb_build_object('phase',raum.phase,'kartengeber_id',raum.kartengeber_id,
      'sortier_start',raum.sortier_start,'sortier_ende',raum.sortier_ende,
      'spielstatus',raum.spielstatus),
    'sitze',(select jsonb_agg(jsonb_build_object(
      'platz_nummer',s.platz,'spieler_id',s.sitz_id,'bereit',s.aktiv,'computer',s.konto_id is null,
      'spieler_name',case when s.konto_id is null then 'Computer ' || (s.platz-raum.menschen)
                          else coalesce(p.spieler_name,'Spieler ' || s.platz) end,
      'land_code',p.land_code) order by s.platz)
      from public.charwali_trainingssitze s left join public.charwali_profile p on p.id = s.konto_id where s.raum_id = ziel),
    'hand',(select jsonb_build_object('karten',s.karten,'entwurf',s.entwurf)
      from public.charwali_trainingssitze s where s.raum_id = ziel and s.konto_id = konto
      and s.packs is null and raum.phase = 'verteilen' and clock_timestamp() >= raum.sortier_start));
end
$$;

revoke all on function public.charwali_training_packs(jsonb,jsonb,boolean),
  public.charwali_training_autopacks(jsonb,jsonb), public.charwali_training_buchen(uuid,integer,uuid,integer),
  public.charwali_training_reihenfolge(uuid[],uuid), public.charwali_training(text,uuid,integer,jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.charwali_training(text,uuid,integer,jsonb) to authenticated;
notify pgrst, 'reload schema';

commit;
