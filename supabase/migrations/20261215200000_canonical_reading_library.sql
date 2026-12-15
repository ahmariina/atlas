
alter table atlas_circle_private.reading_plans add constraint reading_plans_owner_id_unique unique(user_id,id);
alter table atlas_circle_private.posts add column reading_plan_id uuid;
alter table atlas_circle_private.club_posts add column reading_plan_id uuid;
alter table atlas_circle_private.posts add constraint posts_reading_plan_fk foreign key(user_id,reading_plan_id) references atlas_circle_private.reading_plans(user_id,id);
alter table atlas_circle_private.club_posts add constraint club_posts_reading_plan_fk foreign key(user_id,reading_plan_id) references atlas_circle_private.reading_plans(user_id,id);
create index posts_reading_plan_idx on atlas_circle_private.posts(user_id,reading_plan_id) where reading_plan_id is not null;
create index club_posts_reading_plan_idx on atlas_circle_private.club_posts(user_id,reading_plan_id) where reading_plan_id is not null;
create function atlas_circle_private.same_author(a text,b text) returns boolean language sql immutable set search_path='' as $$
 select case when atlas_circle_private.author_norm(a)=atlas_circle_private.author_norm(b) then true
 else exists (
 select 1 from (select regexp_split_to_array(trim(regexp_replace(replace(lower(coalesce(a,'')),'ё','е'),'[^[:alnum:]]+',' ','g')),' ') x,
 regexp_split_to_array(trim(regexp_replace(replace(lower(coalesce(b,'')),'ё','е'),'[^[:alnum:]]+',' ','g')),' ') y) z
 where cardinality(x)=cardinality(y) and cardinality(x)>=2
 and not exists(select 1 from generate_subscripts(x,1) i where x[i]<>y[i] and not ((length(x[i])=1 or length(y[i])=1) and left(x[i],1)=left(y[i],1)))
 and exists(select 1 from generate_subscripts(x,1) i where x[i]=y[i] and length(x[i])>1)
 ) end
$$;
revoke all on function atlas_circle_private.same_author(text,text) from public,anon,authenticated;
create function atlas_circle_private.match_plan(uid uuid,t text,a text) returns uuid language plpgsql stable set search_path='' as $$
declare ids uuid[];
begin
 select array_agg(id order by created_at,id) into ids from atlas_circle_private.reading_plans where user_id=uid and atlas_circle_private.norm(title)=atlas_circle_private.norm(t) and atlas_circle_private.same_author(author,a);
 if cardinality(ids)>1 then raise exception 'Найдено несколько совпадений. Сначала объедини дубликаты в библиотеке.';end if;
 return ids[1];
end $$;
revoke all on function atlas_circle_private.match_plan(uuid,text,text) from public,anon,authenticated;
create function atlas_circle_private.sync_plan_status() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status is distinct from old.status then
  if new.status='planned' and (exists(select 1 from atlas_circle_private.posts where user_id=new.user_id and reading_plan_id=new.id) or exists(select 1 from atlas_circle_private.club_posts where user_id=new.user_id and reading_plan_id=new.id)) then raise exception 'Опубликованную книгу можно читать или отложить';end if;
  update atlas_circle_private.posts set status=new.status,updated_at=now() where user_id=new.user_id and reading_plan_id=new.id and book_id is null and status<>new.status;
  update atlas_circle_private.club_posts set status=new.status,updated_at=now() where user_id=new.user_id and reading_plan_id=new.id and book_id is null and status<>new.status;
 end if;return new;
end $$;
revoke all on function atlas_circle_private.sync_plan_status() from public,anon,authenticated;
create trigger sync_plan_status after update of status on atlas_circle_private.reading_plans for each row execute function atlas_circle_private.sync_plan_status();
create function atlas_circle_private.sync_post_status() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.reading_plan_id is not null and new.book_id is null and new.status in ('reading','postponed') and new.status is distinct from old.status then
 update atlas_circle_private.reading_plans set status=new.status,updated_at=now() where user_id=new.user_id and id=new.reading_plan_id and status<>new.status;
 end if;return new;
end $$;
revoke all on function atlas_circle_private.sync_post_status() from public,anon,authenticated;
create trigger sync_post_status after update of status on atlas_circle_private.posts for each row execute function atlas_circle_private.sync_post_status();
create trigger sync_post_status after update of status on atlas_circle_private.club_posts for each row execute function atlas_circle_private.sync_post_status();
create function atlas_circle_private.attach_reading_post(uid uuid,pid uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare p record; rid uuid; geo text[]; done_ids text[]; current_status text; data jsonb;
begin
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0));
 select * into p from atlas_circle_private.club_posts_all where id=pid and user_id=uid;
 if not found then return null;end if;
 if p.book_id is not null then
 update atlas_circle_private.posts set reading_plan_id=null where id=pid and user_id=uid and reading_plan_id is not null;
 update atlas_circle_private.club_posts set reading_plan_id=null where id=pid and user_id=uid and reading_plan_id is not null;
 return null;end if;
 select array_agg(b.id) into done_ids from public.atlas_books b where b.user_id=uid and atlas_circle_private.norm(b.title)=atlas_circle_private.norm(p.title) and atlas_circle_private.same_author(b.author,p.author);
 if cardinality(done_ids)=1 then
 update atlas_circle_private.posts set book_id=done_ids[1],reading_plan_id=null,status='finished' where id=pid and user_id=uid;
 update atlas_circle_private.club_posts set book_id=done_ids[1],reading_plan_id=null,status='finished' where id=pid and user_id=uid;
 return null;end if;
 select coalesce(array_agg(distinct l.country),'{}') into geo from atlas_circle_private.club_locations_all l where l.club_id=p.club_id and l.post_id=pid;
 current_status:=case when p.status='postponed' then 'postponed' else 'reading' end;
 rid:=atlas_circle_private.match_plan(uid,p.title,p.author);
 if rid is null then
 insert into atlas_circle_private.reading_plans(id,user_id,title,author,countries,cover_url,custom_cover,status) values(gen_random_uuid(),uid,p.title,p.author,geo,p.cover_url,p.custom_cover,current_status) returning id into rid;
 else
 update atlas_circle_private.reading_plans r set author=case when length(p.author)>length(r.author) then p.author else r.author end,
 countries=array(select distinct x from unnest(r.countries||geo) x order by x),cover_url=coalesce(r.cover_url,p.cover_url),custom_cover=coalesce(r.custom_cover,p.custom_cover),status=current_status,updated_at=now()
 where r.user_id=uid and r.id=rid;
 end if;
 update atlas_circle_private.posts set reading_plan_id=rid,status=current_status where id=pid and user_id=uid;
 update atlas_circle_private.club_posts set reading_plan_id=rid,status=current_status where id=pid and user_id=uid;
 select coalesce(jsonb_object_agg(k,v),'{}') into data from atlas_circle_private.reading_library_details d cross join lateral jsonb_each(d.details) e(k,v)
 where d.user_id=uid and d.source='club' and d.item_id=pid and v not in ('null'::jsonb,'""'::jsonb);
 if data<>'{}'::jsonb then
 insert into atlas_circle_private.reading_library_details(user_id,source,item_id,details) values(uid,'personal',rid,data)
 on conflict(user_id,source,item_id) do update set details=excluded.details||coalesce((select jsonb_object_agg(k,v) from jsonb_each(atlas_circle_private.reading_library_details.details) e(k,v) where v not in ('null'::jsonb,'""'::jsonb)),'{}');
 end if;
 return rid;
end $$;
revoke all on function atlas_circle_private.attach_reading_post(uuid,uuid) from public,anon,authenticated;
do $$
declare s text; n text;
begin
 select pg_get_functiondef('atlas_circle_private.feed_publish_full(uuid,text,text,text,text,text,text,text,text[])'::regprocedure) into s;
 n:=replace(s,'return result;','perform atlas_circle_private.attach_reading_post(uid,result); return result;');
 if n=s then raise exception 'Unexpected feed_publish_full definition';end if;execute n;
 select pg_get_functiondef('atlas_circle_private.club_publish(uuid,uuid,text,text,text,text,text,text,text,text[])'::regprocedure) into s;
 n:=replace(s,'return rid;','perform atlas_circle_private.attach_reading_post(uid,rid); return rid;');
 if n=s then raise exception 'Unexpected club_publish definition';end if;execute n;
 select pg_get_functiondef('atlas_circle_private.plan_save(uuid,text,text,text[],text,text)'::regprocedure) into s;
 n:=replace(s,'select id into rid from atlas_circle_private.reading_plans where user_id=uid and atlas_circle_private.norm(title)=atlas_circle_private.norm(p_title) and atlas_circle_private.author_norm(author)=atlas_circle_private.author_norm(p_author) limit 1;',
 'perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0)); rid:=atlas_circle_private.match_plan(uid,p_title,p_author);');
 if n=s then raise exception 'Unexpected plan_save definition';end if;execute n;
end $$;
create or replace function atlas_circle_private.own_reading_queue() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'club_id',p.club_id,'user_id',p.user_id,'title',p.title,'author',p.author,'status',p.status,'sticker',p.sticker,'cover_url',p.cover_url,'has_custom_cover',p.custom_cover is not null,'updated_at',p.updated_at,'countries',array(select l.country from atlas_circle_private.club_locations_all l where l.club_id=p.club_id and l.post_id=p.id order by l.country)) order by p.published_at desc,p.id desc),'[]'::jsonb)
 from atlas_circle_private.club_posts_all p where auth.uid() is not null and p.user_id=auth.uid() and atlas_circle_private.is_club_member(p.club_id,p.user_id) and p.book_id is null
 and not exists(select 1 from atlas_circle_private.posts x where x.id=p.id and x.reading_plan_id is not null)
 and not exists(select 1 from atlas_circle_private.club_posts x where x.id=p.id and x.reading_plan_id is not null)
 and not exists(select 1 from public.atlas_books b where b.user_id=p.user_id and b.id='club-'||p.id::text)
$$;
create or replace function atlas_circle_private.feed_link_finished_book() returns trigger language plpgsql security definer set search_path='' as $$
declare rid uuid; pid uuid;
begin
 if new.user_id is distinct from auth.uid() then return new;end if;
 if new.id ~ '^club-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
 pid:=substr(new.id,6)::uuid;
 select reading_plan_id into rid from atlas_circle_private.posts where user_id=new.user_id and id=pid;
 if rid is null then select reading_plan_id into rid from atlas_circle_private.club_posts where user_id=new.user_id and id=pid;end if;
 update atlas_circle_private.posts set book_id=new.id,reading_plan_id=null,status='finished',updated_at=now() where user_id=new.user_id and id=pid and book_id is null;
 update atlas_circle_private.club_posts set book_id=new.id,reading_plan_id=null,status='finished',updated_at=now() where user_id=new.user_id and id=pid and book_id is null;
 elsif new.id ~ '^plan-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then rid:=substr(new.id,6)::uuid;
 elsif tg_op='INSERT' then rid:=atlas_circle_private.match_plan(new.user_id,new.title,new.author);
 end if;
 if rid is not null then
 update atlas_circle_private.posts set book_id=new.id,reading_plan_id=null,status='finished',updated_at=now() where user_id=new.user_id and reading_plan_id=rid;
 update atlas_circle_private.club_posts set book_id=new.id,reading_plan_id=null,status='finished',updated_at=now() where user_id=new.user_id and reading_plan_id=rid;
 delete from atlas_circle_private.reading_plans where user_id=new.user_id and id=rid;
 end if;
 return new;
end $$;
do $$
declare p record;
begin
 for p in select user_id,id from atlas_circle_private.club_posts_all where book_id is null order by published_at,id loop
 perform atlas_circle_private.attach_reading_post(p.user_id,p.id);
 end loop;
end $$;
