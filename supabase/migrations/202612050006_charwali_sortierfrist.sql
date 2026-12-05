begin;

alter table public.charwali_spieler_karten add column sortier_entwurf jsonb not null default '[[],[],[],[]]';

-- Vollständige Packs bleiben an ihrem Index. Karten in begonnenen Packs
-- sind ebenfalls gebunden. Bevorzugt werden Ergänzungen zwischen den
-- Stärken der benachbarten Packs, soweit die vorhandenen Karten das erlauben.
create function public.charwali_tisch_autopacks(p_hand jsonb, p_entwurf jsonb)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  ergebnis jsonb := p_entwurf;
  rest jsonb;
  pack jsonb;
  zusatz jsonb;
  bedarf integer;
  obergrenze integer[];
  untergrenze integer[];
begin
  if p_entwurf = '[[],[],[],[]]'::jsonb then
    return public.charwali_training_autopacks(p_hand, p_entwurf);
  end if;
  if (public.charwali_pack_wert(p_entwurf->0))[1] = 7 then
    return jsonb_build_array(p_entwurf->0, '[]'::jsonb, '[]'::jsonb, '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(k order by k->>'id'), '[]') into rest from jsonb_array_elements(p_hand) k
  where not exists (select from jsonb_array_elements(p_entwurf) p, jsonb_array_elements(p) e
                    where e->>'id' = k->>'id');
  for i in 0..3 loop
    pack := ergebnis->i;
    bedarf := 3-jsonb_array_length(pack);
    if bedarf <= 0 then continue; end if;
    obergrenze := case when i=0 then array[8] else public.charwali_pack_wert(ergebnis->(i-1)) end;
    select coalesce((select public.charwali_pack_wert(ergebnis->j) from generate_series(i+1,3) j
      where jsonb_array_length(ergebnis->j)=3 order by j limit 1),array[0]) into untergrenze;

    with recursive auswahl(karten,letzte,anzahl) as (
      select '[]'::jsonb,0::bigint,0
      union all
      select a.karten || jsonb_build_array(k),n,a.anzahl+1 from auswahl a
      cross join jsonb_array_elements(rest) with ordinality r(k,n)
      where n>a.letzte and a.anzahl<bedarf
    ), bewertung as (
      select karten,public.charwali_pack_wert(pack || karten) wert from auswahl where anzahl=bedarf
    )
    select karten into strict zusatz from bewertung
    order by (wert between untergrenze and obergrenze) desc, (wert<=obergrenze) desc,
             wert desc,karten limit 1;

    ergebnis := jsonb_set(ergebnis,array[i::text],pack || zusatz);
    select coalesce(jsonb_agg(k),'[]') into rest from jsonb_array_elements(rest) k
    where not zusatz @> jsonb_build_array(k);
  end loop;
  return ergebnis;
end
$$;

create function public.charwali_tisch_packs_abschliessen(p_tisch uuid,p_spieler uuid,p_packs jsonb)
returns void language sql
set search_path = pg_catalog, public, pg_temp
as $$
  update public.charwali_spieler_karten h set packs=p_packs, sortieren_fertig=true,
    aktualisiert_am=clock_timestamp(),
    abgelegte_restkarten=(select coalesce(jsonb_agg(k),'[]') from jsonb_array_elements(h.karten) k
      where not exists (select from jsonb_array_elements(p_packs) p, jsonb_array_elements(p) e
                        where e->>'id'=k->>'id'))
  where h.tisch_id=p_tisch and h.spieler_id=p_spieler and not h.sortieren_fertig
$$;

-- Aufrufer serialisieren über die Tischzeile, wie Verteilung und Aufdecken.
create function public.charwali_tisch_sortierung(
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

  if jetzt>=frist then
    for hand in select * from public.charwali_spieler_karten
      where tisch_id=p_tisch and spieler_id=any(sitze) and not sortieren_fertig order by spieler_id
    loop
      ergebnis := public.charwali_tisch_autopacks(hand.karten,hand.sortier_entwurf);
      perform public.charwali_tisch_packs_abschliessen(p_tisch,hand.spieler_id,ergebnis);
    end loop;
    fertig_geaendert := true;
  elsif p_aktion<>'frist' then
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

  return jsonb_build_object('erfolg',p_aktion='frist' or jetzt<frist,
    'meldung',case when p_aktion<>'frist' and jetzt>=frist then 'Die Sortierzeit ist abgelaufen. Die Packs wurden automatisch vervollständigt.' end);
end
$$;

alter function public.charwali_spiel_aktion(uuid,bigint,text,jsonb) rename to charwali_spiel_aktion_vor_sortierfrist;
revoke all on function public.charwali_spiel_aktion_vor_sortierfrist(uuid,bigint,text,jsonb)
  from public, anon, authenticated, service_role;

create function public.charwali_spiel_aktion(p_tisch_id uuid,p_revision bigint,p_aktion text,p_argumente jsonb)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if p_aktion in ('packs_entwurf','packs_speichern','sortierfrist_pruefen') then
    if auth.uid() is null then raise insufficient_privilege using message = 'Bitte zuerst anmelden.'; end if;
    perform 1 from public.charwali_tische where id=p_tisch_id and not wartung for update;
    if not found then raise exception 'Dieser Tisch ist nicht verfügbar.'; end if;
    if not exists (select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and spieler_id=auth.uid()) then
      raise insufficient_privilege using message = 'Du sitzt nicht an diesem Tisch.';
    end if;
    return public.charwali_tisch_sortierung(p_tisch_id,
      case when p_aktion='sortierfrist_pruefen' then 'frist' else p_aktion end,p_argumente);
  end if;
  return public.charwali_spiel_aktion_vor_sortierfrist(p_tisch_id,p_revision,p_aktion,p_argumente);
end
$$;

-- Wenn pg_cron verfügbar ist, laufen auch ganz verlassene Browser bis zum
-- Aufdeckbeginn weiter. Jeder verbundene Sitz kann dieselbe Prüfung auslösen.
create function public.charwali_sortierfristen_abarbeiten()
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  tisch uuid;
begin
  for tisch in select t.id from public.charwali_tische t join public.charwali_spiele s on s.tisch_id=t.id
    where not t.wartung and s.phase='verteilen' and clock_timestamp()>=coalesce(s.sortier_ende,
      s.sortier_start + interval '90 seconds',s.aktualisiert_am + interval '90 seconds')
    order by t.id for update of t skip locked
  loop
    perform public.charwali_tisch_sortierung(tisch,'frist','{}');
  end loop;
end
$$;

revoke all on function public.charwali_tisch_autopacks(jsonb,jsonb),
  public.charwali_tisch_packs_abschliessen(uuid,uuid,jsonb), public.charwali_tisch_sortierung(uuid,text,jsonb),
  public.charwali_sortierfristen_abarbeiten() from public, anon, authenticated, service_role;
revoke all on function public.charwali_spiel_aktion(uuid,bigint,text,jsonb) from public, anon;
grant execute on function public.charwali_spiel_aktion(uuid,bigint,text,jsonb) to authenticated;

do $$
begin
  if exists (select from pg_extension where extname='pg_cron') then
    perform cron.schedule('charwali-sortierfristen', '5 seconds', 'select public.charwali_sortierfristen_abarbeiten()');
  end if;
end
$$;

notify pgrst, 'reload schema';
commit;
