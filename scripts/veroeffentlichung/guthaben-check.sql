do $$
begin
  if (select pruefsumme from charwali_rollout.guthaben where singleton) is distinct from
    (select encode(sha256(convert_to(jsonb_agg(to_jsonb(s) order by s.id)::text,'UTF8')),'hex')
      from public.spielstaende s)
  then raise exception 'Guthabenbestand seit der Migration abweichend.'; end if;
  if (select konten_pruefsumme from charwali_rollout.guthaben where singleton) is distinct from
    (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(u) order by u.id), '[]'::jsonb)::text,'UTF8')),'hex')
      from auth.users u)
  then raise exception 'Kontenbestand seit der Migration abweichend.'; end if;
  if (select profile_pruefsumme from charwali_rollout.guthaben where singleton) is distinct from
    (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(p) order by p.id), '[]'::jsonb)::text,'UTF8')),'hex')
      from public.charwali_profile p)
  then raise exception 'Profilbestand seit der Migration abweichend.'; end if;
end $$;
