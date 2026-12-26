begin;
create table charwali_konto.praesenz (
  konto_id uuid primary key references auth.users(id) on delete cascade,
  gemeldet timestamptz not null
);
create index charwali_praesenz_zeit on charwali_konto.praesenz(gemeldet);
alter table charwali_konto.praesenz enable row level security;
revoke all on charwali_konto.praesenz from public, anon, authenticated, service_role;

create function public.charwali_online()
returns jsonb language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  konto uuid := auth.uid();
  zeit timestamptz := clock_timestamp();
  grenze timestamptz := zeit - interval '60 seconds';
begin
  if konto is null or charwali_konto.ist_aktiv() is not true then
    raise insufficient_privilege;
  end if;
  delete from charwali_konto.praesenz where gemeldet < grenze;
  insert into charwali_konto.praesenz as p values(konto,zeit)
  on conflict(konto_id) do update set gemeldet=excluded.gemeldet
    where p.gemeldet < excluded.gemeldet - interval '5 seconds';

  return (
    with online as (
      select p.konto_id from charwali_konto.praesenz p
      where p.gemeldet >= grenze
        and not exists(select from charwali_konto.deaktivierungen d where d.konto_id=p.konto_id)
    )
    select jsonb_build_object('menschen',(select count(*) from online),
      'tische',(select count(distinct s.tisch_id) from public.charwali_sitzplaetze s
        join online o on o.konto_id=s.spieler_id
        join public.charwali_tische t on t.id=s.tisch_id
        where not s.computer and s.status='besetzt' and s.zuletzt_aktiv >= grenze
          and not t.wartung and not t.automatisch_inaktiv))
  );
end $$;
revoke all on function public.charwali_online() from public,anon,service_role;
grant execute on function public.charwali_online() to authenticated;
notify pgrst,'reload schema';
commit;
