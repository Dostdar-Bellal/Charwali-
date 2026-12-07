insert into auth.users select ('a1000000-0000-4000-8000-00000000000'||n)::uuid from generate_series(1,6) n;
insert into public.charwali_profile(id,spieler_name,land_code)
  select id,'Rechtetest '||right(id::text,1),'DE' from auth.users;
update public.spielstaende s set spielstand=jsonb_build_object('token',x.token,'bestand',true)
  from (values (1,0),(2,20),(3,50),(4,100),(5,100),(6,200)) x(n,token) where right(s.id::text,1)::int=x.n;

insert into public.charwali_tische(id,tisch_nummer,einsatz,gruppenplatz)
  values ('a2000000-0000-4000-8000-000000000001',801,5,20);
insert into public.charwali_sitzplaetze(tisch_id,platz_nummer,spieler_id,spieler_name,status,bereit,zuletzt_aktiv)
  select 'a2000000-0000-4000-8000-000000000001',right(id::text,1)::int-1,id,spieler_name,
    'besetzt',true,clock_timestamp() from public.charwali_profile where right(id::text,1) in ('2','3','4','5');
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,kartengeber_id,spielstatus)
  values ('a2000000-0000-4000-8000-000000000001','bereit',0,'a1000000-0000-4000-8000-000000000002','{"revision":7,"topf":0}');
insert into public.charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
  values (gen_random_uuid(),1,'a2000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000002',20,1);

-- Nachbildung des nur im Altschema vorhandenen Objekts und zu breiter Alt-ACLs.
create table public.charwali_private_karten(id bigint generated always as identity, geheim text);
insert into public.charwali_private_karten(geheim) values ('synthetische Altkarte');
create view public.charwali_test_altansicht as select id,spielstand from public.spielstaende;
create function public.charwali_test_altrpc() returns integer language sql security definer as 'select 1';
grant all on all tables in schema public to anon,authenticated;
grant all on all sequences in schema public to anon,authenticated;
grant execute on all functions in schema public to anon,authenticated;
grant update(spielstand) on public.spielstaende to authenticated;
grant update(spieler_name) on public.charwali_profile to authenticated;
grant update(spieler_id) on public.charwali_sitzplaetze to authenticated;
grant create on schema public to anon,authenticated;
alter default privileges grant all on tables to anon,authenticated;
alter default privileges in schema public grant all on tables to anon,authenticated;
alter default privileges in schema public grant all on sequences to anon,authenticated;
alter default privileges in schema public grant execute on functions to anon,authenticated;

create policy test_alt_guthaben on public.spielstaende for all to authenticated using (true) with check (true);
alter table public.charwali_profile enable row level security;
create policy test_alt_profil on public.charwali_profile for all to authenticated using (true) with check (true);
create policy test_alt_karten on public.charwali_spieler_karten for all to authenticated using (true) with check (true);
create policy test_alt_sitze on public.charwali_sitzplaetze for all to authenticated using (true) with check (true);

create schema test_api;
create function test_api.bestand() returns jsonb language sql stable as $$
  select jsonb_build_array(
    (select jsonb_agg(to_jsonb(k) order by id) from auth.users k),
    (select jsonb_agg(to_jsonb(p) order by id) from public.charwali_profile p),
    (select jsonb_agg(to_jsonb(g) order by id) from public.spielstaende g),
    (select jsonb_agg(to_jsonb(k) order by id) from public.charwali_private_karten k),
    (select jsonb_agg(to_jsonb(b) order by hand_id,runde) from public.charwali_gebuehrenbuchungen b),
    (select jsonb_agg(to_jsonb(s) order by id) from public.charwali_spiele s),
    (select jsonb_agg(to_jsonb(s) order by id) from public.charwali_sitzplaetze s),
    (select jsonb_agg(to_jsonb(k) order by tisch_id,spieler_id) from public.charwali_spieler_karten k)
  )
$$;
create table test_api.vorher as select test_api.bestand() as bestand;
