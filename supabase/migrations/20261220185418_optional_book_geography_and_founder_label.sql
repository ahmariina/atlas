
alter table public.atlas_books drop constraint atlas_books_countries_check;
alter table public.atlas_books add constraint atlas_books_countries_check check (cardinality(countries) between 0 and 250);
do $$
declare s text; t text;
begin
 select pg_get_functiondef('atlas_circle_private.club_publish(uuid,uuid,text,text,text,text,text,text,text,text[])'::regprocedure) into s;
 t:=replace(s,'coalesce(cardinality(countries),0) not between 1 and 250','coalesce(cardinality(countries),0)>250');
 t:=replace(t,'if char_length(t) not between 1 and 200','countries:=coalesce(countries,''{}''::text[]); if char_length(t) not between 1 and 200');
 if t=s then raise exception 'club_publish patch missing';end if;execute t;
 select pg_get_functiondef('atlas_circle_private.feed_publish_full(uuid,text,text,text,text,text,text,text,text[])'::regprocedure) into s;
 t:=replace(s,'coalesce(cardinality(p_countries),0) not between 1 and 250','coalesce(cardinality(p_countries),0)>250');
 t:=replace(t,'if coalesce(cardinality(p_countries),0)>250','p_countries:=coalesce(p_countries,''{}''::text[]); if coalesce(cardinality(p_countries),0)>250');
 t:=replace(t,'Укажи хотя бы одну страну действия','Проверь страны действия');
 if t=s then raise exception 'feed_publish_full patch missing';end if;execute t;
 select pg_get_functiondef('atlas_circle_private.club_feed(uuid,timestamptz,uuid)'::regprocedure) into s;
 t:=replace(s,'as name,coalesce(pr.avatar_preset,0)','as name,exists(select 1 from atlas_circle_private.clubs fc where fc.id=''00000000-0000-4000-8000-000000000002'' and fc.owner_id=p.user_id) as is_founder,coalesce(pr.avatar_preset,0)');
 if t=s then raise exception 'founder flag patch missing';end if;execute t;
end $$;
