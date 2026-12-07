begin;

-- Die API-Rollen erhalten für CHARWALI eine Positivliste. Das gilt auch
-- für Altobjekte, die im versionierten Schema nicht angelegt werden.
do $$
declare objekt record;
begin
  for objekt in
    select c.oid::regclass as relation, c.relkind,
      (select string_agg(quote_ident(a.attname), ', ' order by a.attnum)
       from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped) as spalten
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and (c.relname like 'charwali\_%' or c.relname='spielstaende')
      and c.relkind in ('r','p','v','m','f','S')
  loop
    if objekt.relkind='S' then
      execute format('revoke all on sequence %s from public, anon, authenticated',objekt.relation);
    else
      execute format('revoke all on table %s from public, anon, authenticated',objekt.relation);
      if objekt.spalten is not null then
        execute format('revoke all (%s) on table %s from public, anon, authenticated',
          objekt.spalten,objekt.relation);
      end if;
      if objekt.relkind in ('r','p') then
        execute format('alter table %s enable row level security',objekt.relation);
      end if;
    end if;
  end loop;

  for objekt in
    select p.oid::regprocedure as signatur,p.prosecdef,
      exists (select from unnest(p.proconfig) wert where wert like 'search_path=%') as hat_suchpfad
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname like 'charwali\_%' and p.prokind='f'
  loop
    execute format('revoke all on function %s from public, anon, authenticated',objekt.signatur);
    if objekt.prosecdef and not objekt.hat_suchpfad then
      execute format('alter function %s set search_path = pg_catalog, public, pg_temp',objekt.signatur);
    end if;
  end loop;
end
$$;

-- Ohne CREATE-Recht können API-Rollen keine Namen im Suchpfad überlagern.
revoke create on schema public from public, anon, authenticated;

-- Standardrechte sind an die erstellende Rolle gebunden. Sowohl globale
-- als auch öffentliche Schema-Defaults der Migrationsrolle bereinigen.
alter default privileges revoke all on tables from public, anon, authenticated;
alter default privileges revoke all on sequences from public, anon, authenticated;
alter default privileges revoke execute on functions from public, anon, authenticated;
alter default privileges in schema public revoke all on tables from public, anon, authenticated;
alter default privileges in schema public revoke all on sequences from public, anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

-- Restriktive Regeln begrenzen auch historische permissive Policies.
-- Die eigene permissive Regel stellt den Zugriff auf allen Altständen her.
create policy charwali_api_guthaben_eigen on public.spielstaende
  for select to authenticated using (id=(select auth.uid()));
create policy charwali_api_guthaben_grenze on public.spielstaende
  as restrictive for select to authenticated using (id=(select auth.uid()));

create policy charwali_api_profil_eigen on public.charwali_profile
  for select to authenticated using (id=(select auth.uid()));
create policy charwali_api_profil_grenze on public.charwali_profile
  as restrictive for select to authenticated using (id=(select auth.uid()));

create policy charwali_api_karten_eigen on public.charwali_spieler_karten
  for select to authenticated using (spieler_id=(select auth.uid()));
create policy charwali_api_karten_grenze on public.charwali_spieler_karten
  as restrictive for select to authenticated using (spieler_id=(select auth.uid()));

create policy charwali_api_spiele_lesen on public.charwali_spiele
  for select to authenticated using ((select auth.uid()) is not null);
create policy charwali_api_sitze_lesen on public.charwali_sitzplaetze
  for select to authenticated using ((select auth.uid()) is not null);
-- Der bestehende Wartungstrigger prüft den Tisch beim Bereitschaftswechsel
-- mit den Rechten des Spielers.
create policy charwali_api_tisch_wartung_lesen on public.charwali_tische
  for select to authenticated using ((select auth.uid()) is not null);
create policy charwali_api_sitz_eigen on public.charwali_sitzplaetze
  for update to authenticated using (spieler_id=(select auth.uid()))
  with check (spieler_id=(select auth.uid()));
create policy charwali_api_sitz_grenze on public.charwali_sitzplaetze
  as restrictive for update to authenticated using (spieler_id=(select auth.uid()))
  with check (spieler_id=(select auth.uid()));

grant select (id, spielstand) on public.spielstaende to authenticated;
grant select (id, spieler_name, land_code, profilfoto) on public.charwali_profile to authenticated;
grant select (tisch_id, spieler_id, karten, sortier_entwurf) on public.charwali_spieler_karten to authenticated;
grant select on public.charwali_spiele, public.charwali_sitzplaetze to authenticated;
grant select (id, wartung) on public.charwali_tische to authenticated;
grant update (bereit, zuletzt_aktiv) on public.charwali_sitzplaetze to authenticated;

grant execute on function
  public.charwali_lobby_tische(),
  public.charwali_tisch_vorschau_aktualisieren(uuid),
  public.charwali_tisch_beitreten(integer),
  public.charwali_tischbelegung(),
  public.charwali_tischbelegung(uuid),
  public.charwali_tischlaender(uuid),
  public.charwali_spiel_aktion(uuid,bigint,text,jsonb),
  public.charwali_tischeinladung_anzeigen(uuid),
  public.charwali_tischeinladung_beitreten(uuid),
  public.charwali_tischeinladung_erstellen(uuid,integer),
  public.charwali_ersatz_melden(uuid),
  public.charwali_training(text,uuid,integer,jsonb),
  public.charwali_profil_speichern(text,text),
  public.charwali_profilfoto_speichern(text),
  public.charwali_tischkommunikation_lesen(uuid),
  public.charwali_tischkommunikation_senden(uuid,text,text),
  public.charwali_tischkommunikation_melden(uuid,bigint),
  public.charwali_feedback_senden(text,text),
  public.charwali_feedback_admin(bigint),
  public.charwali_feedback_status(bigint,text),
  public.charwali_ist_administrator(),
  public.charwali_administration(integer),
  public.charwali_gluecksrad_status(),
  public.charwali_gluecksrad_drehen(uuid),
  public.charwali_infovideo_status(),
  public.charwali_infovideo_fortschritt_45s(integer),
  public.charwali_infovideo_drehen()
to authenticated;

-- Weitreichende geerbte Rechte aus einer abweichenden Rollenstruktur
-- sollen auf einem Altstand nicht unbemerkt übrig bleiben.
do $$
declare objekt record;
declare rolle text;
begin
  foreach rolle in array array['anon','authenticated'] loop
    for objekt in
      select c.oid,c.relname,c.relkind from pg_class c
      join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and (c.relname like 'charwali\_%' or c.relname='spielstaende')
        and c.relkind in ('r','p','v','m','f','S')
    loop
      if objekt.relkind='S' then
        if has_sequence_privilege(rolle,objekt.oid,'usage,select,update') then
          raise exception 'Geerbtes Sequenzrecht für % an %.',rolle,objekt.relname;
        end if;
      elsif has_table_privilege(rolle,objekt.oid,'insert,update,delete,truncate,references,trigger')
          or has_any_column_privilege(rolle,objekt.oid,'insert,references')
          or ((rolle<>'authenticated' or objekt.relname<>'charwali_sitzplaetze')
            and has_any_column_privilege(rolle,objekt.oid,'update'))
          or (has_any_column_privilege(rolle,objekt.oid,'select') and
            (rolle='anon' or objekt.relname not in (
              'spielstaende','charwali_profile','charwali_spieler_karten','charwali_spiele','charwali_sitzplaetze','charwali_tische')))
          or exists (select from pg_attribute a where a.attrelid=objekt.oid and a.attnum>0 and not a.attisdropped
            and ((objekt.relname='charwali_sitzplaetze' and a.attname not in ('bereit','zuletzt_aktiv')
                and has_column_privilege(rolle,objekt.oid,a.attnum,'update'))
              or ((objekt.relname='spielstaende' and a.attname not in ('id','spielstand')
                or objekt.relname='charwali_tische' and a.attname not in ('id','wartung')
                or objekt.relname='charwali_profile' and a.attname not in ('id','spieler_name','land_code','profilfoto')
                or objekt.relname='charwali_spieler_karten' and a.attname not in ('tisch_id','spieler_id','karten','sortier_entwurf'))
              and has_column_privilege(rolle,objekt.oid,a.attnum,'select')))) then
        raise exception 'Geerbtes Tabellen- oder Spaltenrecht für % an %.',rolle,objekt.relname;
      end if;
    end loop;

    if has_schema_privilege(rolle,'public','create') or
        (select rolbypassrls or rolsuper from pg_roles where rolname=rolle) then
      raise exception 'Unsichere API-Rollenkonfiguration für %.',rolle;
    end if;
    for objekt in
      select p.oid,p.oid::regprocedure as signatur from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and p.proname like 'charwali\_%' and p.prokind='f'
        and has_function_privilege(rolle,p.oid,'execute')
        and (rolle='anon' or not exists (select from aclexplode(p.proacl) a
          where a.grantee='authenticated'::regrole and a.privilege_type='EXECUTE'))
    loop
      raise exception 'Geerbtes Aufrufrecht für % an %.',rolle,objekt.signatur;
    end loop;
  end loop;
end
$$;

notify pgrst, 'reload schema';
commit;
