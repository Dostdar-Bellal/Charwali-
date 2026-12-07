do $$
begin
  if to_regclass('public.charwali_altblockaden_archiv') is null then
    raise exception 'Die gepruefte historische Tischfreigabe fehlt.';
  end if;
  if not exists (select from public.charwali_altblockaden_archiv where vorgang='altblockaden-1-2') then
    raise exception 'Die gepruefte historische Tischfreigabe fehlt.';
  end if;
  if exists (select from cron.job where jobname like 'charwali-%' and active) then
    raise exception 'Mindestens ein CHARWALI-Worker laeuft bereits.';
  end if;
end $$;
update charwali_rollout.guthaben set workerstart=clock_timestamp();
select cron.alter_job(jobid,active=>true) from cron.job where jobname like 'charwali-%';
commit;
