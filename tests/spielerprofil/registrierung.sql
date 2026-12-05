-- Nur für GoTrue und das Basisschema einer leeren lokalen Testdatenbank.
insert into public.charwali_tische(tisch_nummer,einsatz,wartung)
select n, (array[5,10,20,50,100])[n], n <= 2 from generate_series(1,5) n;

insert into public.charwali_sitzplaetze(tisch_id,platz_nummer)
select id,n from public.charwali_tische cross join generate_series(1,4) n;

create function public.charwali_test_neues_konto() returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  insert into public.charwali_profile(id,spieler_name)
    values (new.id,new.raw_user_meta_data->>'spieler_name');
  insert into public.spielstaende values (new.id,'{"token":200,"bestehend":true}',now());
  return new;
end
$$;

create trigger charwali_test_neues_konto after insert on auth.users
for each row execute function public.charwali_test_neues_konto();
