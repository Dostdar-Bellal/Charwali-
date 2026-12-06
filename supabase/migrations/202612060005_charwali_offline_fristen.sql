begin;

-- Die Anwesenheitszeit ist eine Serverzeit, auch für bestehende Clients.
create function public.charwali_lebenszeichen_zeit()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if current_user='authenticated' then
    new.zuletzt_aktiv := clock_timestamp();
  end if;
  return new;
end
$$;

create trigger charwali_lebenszeichen_zeit
before update of zuletzt_aktiv on public.charwali_sitzplaetze
for each row execute function public.charwali_lebenszeichen_zeit();

create index charwali_sitzplaetze_aktive_frist
  on public.charwali_sitzplaetze (zuletzt_aktiv,tisch_id) where spieler_id is not null;

create or replace function public.charwali_tisch_bereinigen(p_tisch_id uuid)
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
      and (not public.charwali_tisch_freigebbar(s.phase,s.spielstatus)
        or coalesce(s.spielstatus->'rueckmeldungen','{}')<>'{}' or s.spielstatus ? 'ersatzSitze')
  ) then
    return 0;
  end if;

  perform 1 from public.charwali_sitzplaetze where tisch_id=p_tisch_id
    order by platz_nummer for update;
  update public.charwali_sitzplaetze
    set spieler_id=null, spieler_name=null, status='frei', bereit=false, zuletzt_aktiv=null
    where tisch_id=p_tisch_id and spieler_id is not null
      and coalesce(zuletzt_aktiv, '-infinity'::timestamptz) <= clock_timestamp() - case when exists (select from public.charwali_spiele g
        where g.tisch_id=p_tisch_id and g.phase in ('auswertung','vierling','fertig'))
        then interval '90 seconds' else interval '60 seconds' end
      and not exists (select from public.charwali_spiele g where g.tisch_id=p_tisch_id
        and g.phase in ('auswertung','vierling','fertig') and (g.spielstatus->'verwarnungen') ? spieler_id::text);
  get diagnostics anzahl = row_count;
  perform public.charwali_auf_mitspieler_warten(p_tisch_id);
  return anzahl;
end
$$;

-- Die Verteilung verbraucht ausschließlich den bereits gebuchten Spielstand.
-- Aufrufer halten den Tisch exklusiv gesperrt, auch beim manuellen Verteilen.
create function public.charwali_gebuchte_hand_fortsetzen(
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
  kandidaten uuid[];
  gleichstand uuid[];
  ziehungen jsonb;
  hoechster integer;
begin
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

  if not coalesce(spiel.kartengeber_id=any(sitze),false)
      or (p_automatisch and coalesce(spiel.aktualisiert_am,'-infinity') > clock_timestamp()-interval '15 seconds') then
    return jsonb_build_object('erfolg',false);
  end if;

  select array_agg(k order by gen_random_uuid()) into deck from public.charwali_deck() k;
  select jsonb_agg(jsonb_build_object('spieler_id',s.spieler_id,'karten',
    (select jsonb_agg(deck[n] order by n) from generate_subscripts(deck,1) n
     where (array_position(sitze,spiel.kartengeber_id)+n-1)%4+1=s.sitz)))
    into haende from unnest(sitze) with ordinality s(spieler_id,sitz);
  perform public.charwali_karten_austeilen(p_tisch_id,haende);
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

alter function public.charwali_spiel_aktion_intern(uuid,bigint,text,jsonb)
  rename to charwali_spiel_aktion_vor_offline_fristen;
create function public.charwali_spiel_aktion_intern(
  p_tisch_id uuid,p_revision bigint,p_aktion text,p_argumente jsonb
)
returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if p_aktion='verteilen' then
    return public.charwali_gebuchte_hand_fortsetzen(p_tisch_id,p_revision,false);
  end if;
  return public.charwali_spiel_aktion_vor_offline_fristen(p_tisch_id,p_revision,p_aktion,p_argumente);
end
$$;

revoke all on function public.charwali_lebenszeichen_zeit(),
  public.charwali_gebuchte_hand_fortsetzen(uuid,bigint,boolean),
  public.charwali_spiel_aktion_intern(uuid,bigint,text,jsonb),
  public.charwali_spiel_aktion_vor_offline_fristen(uuid,bigint,text,jsonb)
  from public, anon, authenticated, service_role;

create or replace function public.charwali_fristen_abarbeiten()
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  tisch record;
begin
  for tisch in select t.id,s.phase,s.spielstatus from public.charwali_tische t
    left join public.charwali_spiele s on s.tisch_id=t.id
    where not t.wartung and not t.automatisch_inaktiv and (
      (s.phase='neuerGeber' and coalesce(s.aktualisiert_am,'-infinity')<=clock_timestamp()-interval '15 seconds')
      or (s.phase='bereit' and s.spielstatus->>'einsatzGebucht'='true'
        and s.spielstatus->'gleichstandSpieler'<>'[]'::jsonb
        and coalesce(s.aktualisiert_am,'-infinity')<=clock_timestamp()-interval '60 seconds'
        and not exists (select from public.charwali_sitzplaetze p where p.tisch_id=t.id and p.spieler_id is not null
          and p.zuletzt_aktiv>clock_timestamp()-interval '60 seconds'))
      or ((s.id is null or public.charwali_tisch_freigebbar(s.phase,s.spielstatus))
        and coalesce(s.spielstatus->'rueckmeldungen','{}')='{}'
        and not coalesce(s.spielstatus ? 'ersatzSitze',false)
        and exists (select from public.charwali_sitzplaetze p where p.tisch_id=t.id and p.spieler_id is not null
          and coalesce(p.zuletzt_aktiv,'-infinity')<=clock_timestamp()-case when s.phase in ('auswertung','vierling','fertig')
            then interval '90 seconds' else interval '60 seconds' end
          and not coalesce(s.phase in ('auswertung','vierling','fertig')
            and (s.spielstatus->'verwarnungen') ? p.spieler_id::text,false)))
      or (s.phase='verteilen' and clock_timestamp()>=coalesce(s.sortier_ende,
        s.sortier_start + interval '90 seconds',s.aktualisiert_am + interval '90 seconds'))
      or (s.phase='runde' and coalesce((s.spielstatus->>'aufdeckenBis')::timestamptz,'-infinity')<=clock_timestamp())
      or (s.phase in ('auswertung','vierling','fertig') and
        (s.spielstatus ? 'ersatzSitze' or exists (select from
          jsonb_each_text(coalesce(s.spielstatus->'rueckmeldungen','{}')) r where r.value::timestamptz<=clock_timestamp())))
    ) order by t.id for update of t skip locked
  loop
    begin
      if tisch.phase='neuerGeber' or (tisch.phase='bereit' and tisch.spielstatus->>'einsatzGebucht'='true') then
        perform public.charwali_gebuchte_hand_fortsetzen(tisch.id,null,true);
      elsif tisch.phase='verteilen' then
        perform public.charwali_tisch_sortierung(tisch.id,'frist','{}');
      elsif tisch.phase='runde' then
        perform public.charwali_aufdecken(tisch.id,null,true);
      end if;
      perform public.charwali_ersatz_vermitteln(tisch.id);
      if tisch.phase is null or public.charwali_tisch_freigebbar(tisch.phase,tisch.spielstatus) then
        perform public.charwali_tisch_bereinigen(tisch.id);
      end if;
    exception when others then
      raise warning 'CHARWALI-Tisch % konnte nicht verarbeitet werden (%): %',tisch.id,sqlstate,sqlerrm;
    end;
  end loop;
  -- Ein allgemeiner Abbruch kann die Hand-ID löschen, bevor eine wartende
  -- Person wieder die Lobby öffnet. Geschlossene Wartelisten freigeben.
  update public.charwali_ersatzwarteliste q set status='beendet' where q.status='wartet'
    and not exists (select from public.charwali_spiele s where s.tisch_id=q.tisch_id
      and s.spielstatus->>'handId'=q.hand_id::text and
      (coalesce(s.spielstatus->'rueckmeldungen','{}')<>'{}' or s.spielstatus ? 'ersatzSitze'));
end
$$;

notify pgrst, 'reload schema';
commit;
