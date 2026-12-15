
-- Treat the existing foreign key as authoritative even after the private title is edited.
do $$
declare s text; n text;
begin
 select pg_get_functiondef('atlas_circle_private.attach_reading_post(uuid,uuid)'::regprocedure) into s;
 n:=replace(s,'rid:=atlas_circle_private.match_plan(uid,p.title,p.author);',
 'select reading_plan_id into rid from atlas_circle_private.posts where id=pid and user_id=uid;
 if rid is null then select reading_plan_id into rid from atlas_circle_private.club_posts where id=pid and user_id=uid;end if;
 if rid is null then rid:=atlas_circle_private.match_plan(uid,p.title,p.author);end if;');
 if n=s then raise exception 'Unexpected attachment function';end if;execute n;
 -- Serialize writes per reader before updating posts, not after, so parallel club requests do not deadlock.
 select pg_get_functiondef('atlas_circle_private.club_publish(uuid,uuid,text,text,text,text,text,text,text,text[])'::regprocedure) into s;
 n:=replace(s,'if not atlas_circle_private.can_publish(p_club,uid)', 'perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0)); if not atlas_circle_private.can_publish(p_club,uid)');
 if n=s then raise exception 'Unexpected club_publish definition';end if;execute n;
 select pg_get_functiondef('atlas_circle_private.feed_publish_full(uuid,text,text,text,text,text,text,text,text[])'::regprocedure) into s;
 n:=replace(s,'result:=atlas_circle_private.feed_publish_cover(', 'perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0)); result:=atlas_circle_private.feed_publish_cover(');
 if n=s then raise exception 'Unexpected feed_publish_full definition';end if;execute n;
 select pg_get_functiondef('atlas_circle_private.club_set_reading_status(uuid,uuid,text)'::regprocedure) into s;
 n:=replace(s,'if p_club=', 'perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0)); if p_club=');
 if n=s then raise exception 'Unexpected club status function';end if;execute n;
 select pg_get_functiondef('atlas_circle_private.plan_set_status(uuid,text)'::regprocedure) into s;
 n:=replace(s,'update atlas_circle_private.reading_plans','perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text,0)); update atlas_circle_private.reading_plans');
 if n=s then raise exception 'Unexpected plan status function';end if;execute n;
end $$;

create or replace function atlas_circle_private.plan_list() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'status',r.status,'title',r.title,'author',r.author,'countries',r.countries,'cover_url',r.cover_url,'has_custom_cover',r.custom_cover is not null,'updated_at',r.updated_at,
 'post_ids',array(select p.id from atlas_circle_private.posts p where p.user_id=r.user_id and p.reading_plan_id=r.id union all select p.id from atlas_circle_private.club_posts p where p.user_id=r.user_id and p.reading_plan_id=r.id)) order by r.created_at desc,r.id),'[]'::jsonb) from atlas_circle_private.reading_plans r where r.user_id=auth.uid()
$$;
create or replace function atlas_circle_private.plan_delete(p_id uuid) returns boolean language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid();
begin
 if uid is null then return false;end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0));
 if exists(select 1 from atlas_circle_private.posts where user_id=uid and reading_plan_id=p_id) or exists(select 1 from atlas_circle_private.club_posts where user_id=uid and reading_plan_id=p_id) then
 raise exception 'Книга связана с публикациями. Сначала удали публикации или отложи книгу.';
 end if;
 delete from atlas_circle_private.reading_plans where user_id=uid and id=p_id;return found;
end $$;
create function atlas_circle_private.guard_reading_identity() returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.user_id::text,0));
 if exists(select 1 from atlas_circle_private.reading_plans p where p.user_id=new.user_id and p.id<>new.id and atlas_circle_private.norm(p.title)=atlas_circle_private.norm(new.title) and atlas_circle_private.same_author(p.author,new.author)) then raise exception 'Такая книга уже есть в личной библиотеке';end if;
 return new;
end $$;
revoke all on function atlas_circle_private.guard_reading_identity() from public,anon,authenticated;
create trigger guard_reading_identity before insert or update of title,author on atlas_circle_private.reading_plans for each row execute function atlas_circle_private.guard_reading_identity();
create function atlas_circle_private.guard_reading_completion() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.id ~ '^(club|plan)-[0-9a-f]{8}-' then
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.user_id::text,0));
 if exists(select 1 from public.atlas_books b where b.user_id=new.user_id and b.id<>new.id and atlas_circle_private.norm(b.title)=atlas_circle_private.norm(new.title) and atlas_circle_private.same_author(b.author,new.author)) then raise exception 'Эта книга уже сохранена среди прочитанных. Обнови библиотеку.';end if;
 end if;return new;
end $$;
revoke all on function atlas_circle_private.guard_reading_completion() from public,anon,authenticated;
create trigger guard_reading_completion before insert on public.atlas_books for each row execute function atlas_circle_private.guard_reading_completion();
