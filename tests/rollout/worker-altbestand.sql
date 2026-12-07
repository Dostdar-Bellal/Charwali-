insert into public.charwali_tischkommunikation (tisch_id,spieler_id,spieler_name,empfang,art,nachricht,erstellt_am)
select id,'a1000000-0000-4000-8000-000000000001','Test',array[]::bigint[],'chat','Ablaufprobe',now()-interval '25 hours'
from public.charwali_tische where tisch_nummer=1;
