begin isolation level repeatable read read only;
set local search_path = pg_catalog, public, pg_temp;
set local row_security = off;
set local timezone = 'UTC';
set local datestyle = 'ISO, YMD';

do $guard$
begin
  if (select array_agg(version::text order by version) from supabase_migrations.schema_migrations)
      is distinct from array['202612010001','202612010002','202612020001','202612020002','202612030001','202612030002','202612030003','202612040001','202612040002','202612040003','202612050001','202612050002','202612050003','202612050004','202612050005','202612050006','202612050007','202612050008','202612050009','202612050010','202612050011','202612060001','202612060002','202612060003','202612060004','202612060005','202612060006','202612060007','202612060008','202612070001','202612070002'] then
    raise exception 'Charwali-Neu: Erwartet werden die 31 Originalversionen bis 202612070002. Update gestoppt.';
  end if;
  if to_regnamespace('charwali_konto') is not null then
    raise exception 'Kontoschema bereits vorhanden. Bestand vor Update klaeren.';
  end if;
end
$guard$;
do $ruhe$
begin
  if exists (select from public.charwali_spiele s
      where s.phase is null or s.phase not in ('bereit','warten','auswertung','vierling','fertig')
        or coalesce(s.spielstatus->>'topf','0') <> '0'
        or (s.phase in ('bereit','warten') and
          (s.spielstatus->>'handId' is not null or coalesce(s.spielstatus->>'einsatzGebucht','false') <> 'false'))
        or (s.phase in ('auswertung','vierling','fertig') and not exists
          (select from public.charwali_spielabschluesse a where a.tisch_id=s.tisch_id
           and a.hand_id::text=s.spielstatus->>'handId'))) then
    raise exception 'Aktive oder ungeklaerte Spielhand. Update gestoppt.';
  end if;
  if exists (select from public.charwali_sitzplaetze where spieler_id is not null)
    or exists (select from public.charwali_ersatzwarteliste where status='wartet')
    or exists (select from public.charwali_trainingsraeume where phase not in ('trainingWarten','auswertung','vierling','fertig'))
    or exists (select from public.charwali_trainingssitze where aktiv and konto_id is not null) then
    raise exception 'Sitz, Ersatzvermittlung oder Training noch aktiv. Update gestoppt.';
  end if;
end
$ruhe$;
select
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(s) order by s.id), '[]'::jsonb)::text,'UTF8')),'hex') from public.spielstaende s) as guthaben,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(u) order by u.id), '[]'::jsonb)::text,'UTF8')),'hex') from auth.users u) as konten,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(p) order by p.id), '[]'::jsonb)::text,'UTF8')),'hex') from public.charwali_profile p) as profile,
  encode(sha256(convert_to(concat_ws('|',
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from auth.users t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.spielstaende t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_profile t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_spiele t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_tische t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_sitzplaetze t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_spieler_karten t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_ersatzwarteliste t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_spielabschluesse t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_gebuehrenbuchungen t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_trainingsraeume t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_trainingssitze t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_trainingsgewinne t) q)),'UTF8')),'hex') as spielstand
\gset
\echo CHARWALI_AUSGANG :guthaben :konten :profile :spielstand
rollback;
