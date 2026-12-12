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
