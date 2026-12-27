CREATE OR REPLACE FUNCTION atlas_circle_private.club_publish(p_club uuid, p_id uuid, p_book_id text, p_title text, p_author text, p_status text, p_sticker text, p_cover_url text, p_cover_data text, p_countries text[])
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); b public.atlas_books%rowtype; rid uuid; t text; a text; c text; countries text[];
begin
 if uid is null or not atlas_circle_private.is_club_member(p_club,uid) then raise exception 'Сначала присоединись к клубу';end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0)); if not atlas_circle_private.can_publish(p_club,uid) and not exists(select 1 from atlas_circle_private.club_posts_all where club_id=p_club and id=p_id and user_id=uid) then raise exception 'Публиковать может только создатель клуба';end if;
 if exists(select 1 from atlas_circle_private.text_posts where id=p_id) then raise exception 'Идентификатор уже используется';end if;
 if p_id is null or p_status is null or p_status not in ('reading','finished','postponed') or char_length(coalesce(p_sticker,''))>160 then raise exception 'Проверь данные публикации';end if;
 if p_book_id is not null then
 select * into b from public.atlas_books where user_id=uid and id=p_book_id;
 if not found then raise exception 'Книга не найдена в библиотеке';end if;
 t:=b.title;a:=coalesce(b.author,'');c:=b.cover_url;countries:=b.countries;p_status:='finished';p_cover_data:='';
 else t:=btrim(coalesce(p_title,''));a:=btrim(coalesce(p_author,''));c:=p_cover_url;countries:=p_countries;end if;
 countries:=coalesce(countries,'{}'::text[]); if char_length(t) not between 1 and 200 or char_length(a)>150 or coalesce(cardinality(countries),0)>250 or exists(select 1 from unnest(countries) x where x is null or x !~ '^[A-Z]{3}$') then raise exception 'Проверь название, автора и страны действия';end if;
 if c is not null and c !~ '^https://[^[:space:]]{1,2039}$' then c:=null;end if;
 if p_cover_data is not null and p_cover_data<>'' then
 if char_length(p_cover_data)>400000 or p_cover_data !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' or substring(decode(substr(p_cover_data,24),'base64') from 1 for 3)<>decode('ffd8ff','hex') then raise exception 'Некорректная обложка';end if;end if;
 if p_club='00000000-0000-4000-8000-000000000001' then
 if exists(select 1 from atlas_circle_private.club_posts where id=p_id) then raise exception 'Идентификатор уже используется';end if;
 return atlas_circle_private.feed_publish_full(p_id,p_book_id,t,a,p_status,p_sticker,c,p_cover_data,countries);
 end if;
 if exists(select 1 from atlas_circle_private.posts where id=p_id) then raise exception 'Идентификатор уже используется';end if;
 -- The all-user club uses subscriptions for authorization, but book posts retain the membership foreign key.
 if p_club='00000000-0000-4000-8000-000000000002' then
  insert into atlas_circle_private.club_members(club_id,user_id,joined_at,consent_version)
  select p_club,uid,s.joined_at,1 from atlas_circle_private.founder_subscriptions s where s.user_id=uid and s.active
  on conflict(club_id,user_id) do nothing;
 end if;
 insert into atlas_circle_private.club_posts(id,club_id,user_id,book_id,title,author,status,sticker,cover_url,custom_cover)
 values(p_id,p_club,uid,p_book_id,t,a,p_status,btrim(coalesce(p_sticker,'')),c,nullif(p_cover_data,''))
 on conflict(id) do update set book_id=excluded.book_id,title=excluded.title,author=excluded.author,status=excluded.status,sticker=excluded.sticker,cover_url=excluded.cover_url,custom_cover=case when p_cover_data is null then atlas_circle_private.club_posts.custom_cover else nullif(p_cover_data,'') end,updated_at=now()
 where atlas_circle_private.club_posts.user_id=uid and atlas_circle_private.club_posts.club_id=p_club returning id into rid;
 if rid is null then raise exception 'Нельзя редактировать чужую публикацию';end if;
 delete from atlas_circle_private.club_locations where post_id=rid and not(country=any(countries));
 insert into atlas_circle_private.club_locations(post_id,country) select rid,x from unnest(countries) x on conflict do nothing;
 perform atlas_circle_private.attach_reading_post(uid,rid); return rid;
end $function$
