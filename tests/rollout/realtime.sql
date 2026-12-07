set role authenticated;
set request.jwt.claim.sub = 'a1000000-0000-4000-8000-000000000001';
do $$
begin
  assert (select count(*)=1 and min((spielstand->>'token')::integer)=75 from public.spielstaende);
  assert not has_any_column_privilege('public.spielstaende','update');
  assert (select count(*)>0 from public.charwali_spiele);
  assert (select count(*)>0 from public.charwali_sitzplaetze);
end $$;
reset role;
reset request.jwt.claim.sub;

select pg_create_logical_replication_slot('charwali_rollout_test', 'pgoutput', true);
begin;
update public.charwali_spiele g set aktualisiert_am=clock_timestamp()
from public.charwali_tische t where t.id=g.tisch_id and t.tisch_nummer=1;
update public.charwali_sitzplaetze p set bereit=bereit
from public.charwali_tische t where t.id=p.tisch_id and t.tisch_nummer=1 and p.platz_nummer=1;
commit;
do $$
declare
  spiele boolean;
  sitze boolean;
begin
  select bool_or(position(convert_to('charwali_spiele','UTF8') in w.data)>0),
         bool_or(position(convert_to('charwali_sitzplaetze','UTF8') in w.data)>0)
  into spiele, sitze
  from pg_logical_slot_get_binary_changes('charwali_rollout_test',null,null,
    'proto_version','1','publication_names','supabase_realtime') w;
  assert spiele is true and sitze is true, 'Die logische Publikation muss beide Relationen liefern';
end $$;
