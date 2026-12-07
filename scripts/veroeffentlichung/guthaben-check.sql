do $$
begin
  if (select pruefsumme from charwali_rollout.guthaben where singleton) is distinct from
    (select encode(sha256(convert_to(jsonb_agg(to_jsonb(s) order by s.id)::text,'UTF8')),'hex')
      from public.spielstaende s)
  then raise exception 'Guthabenbestand seit der Migration abweichend.'; end if;
end $$;
