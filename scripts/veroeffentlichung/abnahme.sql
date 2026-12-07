with jobstatus as (
  select j.active, d.status
  from cron.job j
  left join lateral (
    select status from cron.job_run_details d
    where d.jobid=j.jobid and d.start_time >= (select workerstart from charwali_rollout.guthaben where singleton)
      and d.end_time is not null
    order by d.end_time desc, d.runid desc limit 1
  ) d on true
  where j.jobname in ('charwali-fristen','charwali-tischreserve','charwali-kommunikation-loeschen')
)
select case when count(*)=3 and count(*) filter (where active and status='succeeded')=3
  then 'ok' else 'wartet' end from jobstatus;
