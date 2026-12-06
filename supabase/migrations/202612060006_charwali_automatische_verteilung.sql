begin;

-- Die manuelle Verteilung verwendet weiterhin die Authentifizierung der
-- installierten Kartenfunktion. Der bestehende Worker speichert nur sein
-- eigenes, unter Sperre erzeugtes Deck direkt in der privaten Kartentabelle.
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
  if cardinality(deck) is distinct from 52 then
    raise exception 'Die Verteilung erfordert ein vollständiges Kartendeck.';
  end if;
  select jsonb_agg(jsonb_build_object('spieler_id',s.spieler_id,'karten',
    (select jsonb_agg(deck[n] order by n) from generate_subscripts(deck,1) n
     where (array_position(sitze,spiel.kartengeber_id)+n-1)%4+1=s.sitz)))
    into haende from unnest(sitze) with ordinality s(spieler_id,sitz);
  if p_automatisch then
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

revoke all on function public.charwali_gebuchte_hand_fortsetzen(uuid,bigint,boolean),
  public.charwali_fristen_abarbeiten()
  from public, anon, authenticated, service_role;

commit;
