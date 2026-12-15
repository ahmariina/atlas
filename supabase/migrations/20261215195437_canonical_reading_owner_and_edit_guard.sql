
-- Before checking for another completed record, verify the authenticated owner.
create or replace function atlas_circle_private.guard_reading_completion() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.user_id is distinct from auth.uid() then return new;end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.user_id::text,0));
 if exists(select 1 from public.atlas_books b where b.user_id=new.user_id and b.id<>new.id and atlas_circle_private.norm(b.title)=atlas_circle_private.norm(new.title) and atlas_circle_private.same_author(b.author,new.author)
 and (new.id ~ '^(club|plan)-[0-9a-f]{8}-' or b.id ~ '^(club|plan)-[0-9a-f]{8}-')) then
 raise exception 'Эта книга уже сохранена среди прочитанных. Обнови библиотеку.';
 end if;return new;
end $$;
do $$
declare s text; n text;
begin
 select pg_get_functiondef('atlas_circle_private.plan_edit(uuid,text,text,text[],text,text)'::regprocedure) into s;
 n:=replace(s,'if exists(select 1 from atlas_circle_private.reading_plans','perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(uid::text,0)); if exists(select 1 from atlas_circle_private.reading_plans');
 if n=s then raise exception 'Unexpected plan_edit definition';end if;execute n;
 select pg_get_functiondef('atlas_circle_private.attach_reading_post(uuid,uuid)'::regprocedure) into s;
 n:=replace(s,'current_status text; data jsonb;','current_status text; data jsonb; already_linked boolean:=false;');
 n:=replace(n,'if rid is null then rid:=atlas_circle_private.match_plan(uid,p.title,p.author);end if;', 'already_linked:=rid is not null; if rid is null then rid:=atlas_circle_private.match_plan(uid,p.title,p.author);end if;');
 n:=replace(n,'author=case when length(p.author)>length(r.author)', 'author=case when not already_linked and length(p.author)>length(r.author)');
 if n=s or position('already_linked boolean' in n)=0 then raise exception 'Unexpected attach definition';end if;execute n;
end $$;
