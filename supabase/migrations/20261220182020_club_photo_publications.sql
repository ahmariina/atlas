
-- Optional photo and long-form caption belong to the publication, not to the book.
alter table atlas_circle_private.posts add column photo_data text, add column photo_body text not null default '';
alter table atlas_circle_private.club_posts add column photo_data text, add column photo_body text not null default '';
alter table atlas_circle_private.posts add constraint posts_photo_valid check ((photo_data is null and photo_body='') or (photo_data is not null and length(photo_data)<=1200000 and photo_data ~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' and char_length(photo_body)<=5000));
alter table atlas_circle_private.club_posts add constraint club_posts_photo_valid check ((photo_data is null and photo_body='') or (photo_data is not null and length(photo_data)<=1200000 and photo_data ~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' and char_length(photo_body)<=5000));

create function atlas_circle_private.club_publish_photo(p_targets jsonb,p_book_id text,p_title text,p_author text,p_status text,p_cover_url text,p_cover_data text,p_countries text[],p_photo text)
returns uuid[] language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); target jsonb; cid uuid; pid uuid; ids uuid[]:='{}'; clubs uuid[]:='{}'; n integer; body text; sticker text;
begin
 if uid is null or jsonb_typeof(p_targets) is distinct from 'array' or p_photo is null then raise exception 'Проверь данные публикации'; end if;
 n:=jsonb_array_length(p_targets);
 if n not between 1 and 10 then raise exception 'Выбери от одного до десяти клубов';end if;
 if p_photo<>'' then
  if length(p_photo)>1200000 or p_photo !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' then raise exception 'Некорректная фотография';end if;
  if substring(decode(substr(p_photo,24),'base64') from 1 for 3)<>decode('ffd8ff','hex') then raise exception 'Некорректная фотография';end if;
 end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0));
 for target in select value from jsonb_array_elements(p_targets) loop
  cid:=(target->>'club_id')::uuid;pid:=(target->>'id')::uuid;
  if cid is null or pid is null or cid=any(clubs) or pid=any(ids) then raise exception 'Клубы и публикации должны быть уникальными';end if;
  if not atlas_circle_private.is_club_member(cid,uid) or (n>1 and not exists(select 1 from atlas_circle_private.clubs where id=cid and owner_id=uid)) then raise exception 'Нет доступа к публикации в клубе';end if;
  body:=btrim(coalesce(target->>'body',''));sticker:=btrim(coalesce(target->>'sticker',''));
  if char_length(body)>5000 or char_length(sticker)>160 then raise exception 'Текст слишком длинный';end if;
  if atlas_circle_private.club_publish(cid,pid,p_book_id,p_title,p_author,p_status,case when p_photo='' then sticker else '' end,p_cover_url,p_cover_data,p_countries) is distinct from pid then raise exception 'Публикация не подтверждена';end if;
  if cid='00000000-0000-4000-8000-000000000001' then
   update atlas_circle_private.posts set photo_data=nullif(p_photo,''),photo_body=case when p_photo='' then '' else body end,updated_at=now() where id=pid and user_id=uid;
  else
   update atlas_circle_private.club_posts set photo_data=nullif(p_photo,''),photo_body=case when p_photo='' then '' else body end,updated_at=now() where id=pid and club_id=cid and user_id=uid;
  end if;
  if not found then raise exception 'Публикация не найдена';end if;
  ids:=array_append(ids,pid);clubs:=array_append(clubs,cid);
 end loop;
 return ids;
end $$;

create function atlas_circle_private.club_photo(p_club uuid,p_id uuid) returns text language sql stable security definer set search_path='' as $$
 select case when p.club_id='00000000-0000-4000-8000-000000000001' then
 (select x.photo_data from atlas_circle_private.posts x where x.id=p.id and x.user_id=p.user_id)
 else (select x.photo_data from atlas_circle_private.club_posts x where x.id=p.id and x.club_id=p.club_id and x.user_id=p.user_id) end
 from atlas_circle_private.club_posts_all p where p.club_id=p_club and p.id=p_id and auth.uid() is not null and atlas_circle_private.is_club_member(p_club,auth.uid()) and atlas_circle_private.is_club_member(p_club,p.user_id)
$$;

create function public.atlas_club_publish_photo(p_targets jsonb,p_book_id text,p_title text,p_author text,p_status text,p_cover_url text,p_cover_data text,p_countries text[],p_photo text)
returns uuid[] language sql set search_path='' as $$
 select atlas_circle_private.club_publish_photo(p_targets,p_book_id,p_title,p_author,p_status,p_cover_url,p_cover_data,p_countries,p_photo)
$$;
create function public.atlas_club_photo(p_club uuid,p_id uuid) returns text language sql stable set search_path='' as $$
 select atlas_circle_private.club_photo(p_club,p_id)
$$;
revoke all on function atlas_circle_private.club_publish_photo(jsonb,text,text,text,text,text,text,text[],text),atlas_circle_private.club_photo(uuid,uuid),public.atlas_club_publish_photo(jsonb,text,text,text,text,text,text,text[],text),public.atlas_club_photo(uuid,uuid) from public,anon,authenticated;
grant execute on function atlas_circle_private.club_publish_photo(jsonb,text,text,text,text,text,text,text[],text),atlas_circle_private.club_photo(uuid,uuid),public.atlas_club_publish_photo(jsonb,text,text,text,text,text,text,text[],text),public.atlas_club_photo(uuid,uuid) to authenticated;

-- The paginated feed contains only photo metadata, never the base64 photo.
do $$
declare s text; n text;
begin
 select pg_get_functiondef('atlas_circle_private.club_feed(uuid,timestamptz,uuid)'::regprocedure) into s;
 n:=replace(s,'p.cover_url,(p.custom_cover is not null) as has_custom_cover,',
 'p.cover_url,(p.custom_cover is not null) as has_custom_cover,
 case when p.kind=''text'' then false else coalesce((select x.photo_data is not null from atlas_circle_private.posts x where p.club_id=''00000000-0000-4000-8000-000000000001'' and x.id=p.id and x.user_id=p.user_id),(select x.photo_data is not null from atlas_circle_private.club_posts x where x.id=p.id and x.club_id=p.club_id and x.user_id=p.user_id),false) end as has_photo,
 case when p.kind=''text'' then '''' else coalesce((select x.photo_body from atlas_circle_private.posts x where p.club_id=''00000000-0000-4000-8000-000000000001'' and x.id=p.id and x.user_id=p.user_id),(select x.photo_body from atlas_circle_private.club_posts x where x.id=p.id and x.club_id=p.club_id and x.user_id=p.user_id),'''') end as photo_body,');
 if n=s then raise exception 'Unexpected club_feed definition';end if;
 execute n;
end $$;
