begin;
create function public.charwali_fristen_abarbeiten()
returns void language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  tisch record;
begin
  for tisch in select t.id,s.phase,s.spielstatus from public.charwali_tische t
    join public.charwali_spiele s on s.tisch_id=t.id
    where not t.wartung and (
      (s.phase='verteilen' and clock_timestamp()>=coalesce(s.sortier_ende,
        s.sortier_start + interval '90 seconds',s.aktualisiert_am + interval '90 seconds'))
      or (s.phase='runde' and coalesce((s.spielstatus->>'aufdeckenBis')::timestamptz,'-infinity')<=clock_timestamp())
      or (s.phase in ('auswertung','vierling','fertig') and
        (s.spielstatus ? 'ersatzSitze' or exists (select from
          jsonb_each_text(coalesce(s.spielstatus->'rueckmeldungen','{}')) r where r.value::timestamptz<=clock_timestamp())))
    ) order by t.id for update of t skip locked
  loop
    begin
      if tisch.phase='verteilen' then
        perform public.charwali_tisch_sortierung(tisch.id,'frist','{}');
      elsif tisch.phase='runde' then
        perform public.charwali_aufdecken(tisch.id,null,true);
      end if;
      perform public.charwali_ersatz_vermitteln(tisch.id);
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

revoke all on function public.charwali_fristen_abarbeiten() from public, anon, authenticated, service_role;
-- Supabase provides pg_cron. Installing it here keeps offline progression
-- part of the rollout. Plain PostgreSQL fixtures without the extension invoke
-- the same worker from a separate local process.
do $$
begin
  if exists (select from pg_available_extensions where name='pg_cron') then
    create extension if not exists pg_cron;
  end if;
  if exists (select from pg_extension where extname='pg_cron') then
    if exists (select from cron.job where jobname='charwali-sortierfristen') then
      perform cron.unschedule('charwali-sortierfristen');
    end if;
    perform cron.schedule('charwali-fristen','1 second','select public.charwali_fristen_abarbeiten()');
  end if;
end
$$;
commit;
