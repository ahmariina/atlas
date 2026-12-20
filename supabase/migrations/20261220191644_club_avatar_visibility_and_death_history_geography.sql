
-- Only the current avatar of an authorized fellow club member is readable.
create or replace function atlas_circle_private.club_avatar_allowed(p_path text)
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
 select 1 from public.atlas_profiles p
 where p.avatar_path=p_path and p_path like p.user_id::text||'/avatar/%'
 and (
 exists(select 1 from atlas_circle_private.club_members_all viewer
 join atlas_circle_private.club_members_all peer on peer.club_id=viewer.club_id
 where viewer.user_id=auth.uid() and peer.user_id=p.user_id and viewer.consent_version=1 and peer.consent_version=1)
 or (atlas_circle_private.is_club_member('00000000-0000-4000-8000-000000000002',auth.uid()) and atlas_circle_private.is_club_member('00000000-0000-4000-8000-000000000002',p.user_id))
 ))
$$;
-- Explicitly remove the incorrectly assigned geography from this one work and its linked publications.
do $$
declare uid uuid; rid uuid; ids uuid[];
begin
 select owner_id into uid from atlas_circle_private.clubs where id='00000000-0000-4000-8000-000000000002';
 select array_agg(id) into ids from atlas_circle_private.reading_plans where user_id=uid and atlas_circle_private.norm(title)=atlas_circle_private.norm('История смерти') and atlas_circle_private.same_author(author,'Сергей Мохов');
 if cardinality(ids) is distinct from 1 then raise exception 'Expected one matching reading record';end if;
 rid:=ids[1];
 delete from atlas_circle_private.post_locations l using atlas_circle_private.posts p where p.id=l.post_id and p.user_id=uid and p.reading_plan_id=rid;
 delete from atlas_circle_private.club_locations l using atlas_circle_private.club_posts p where p.id=l.post_id and p.user_id=uid and p.reading_plan_id=rid;
 update atlas_circle_private.reading_plans set countries='{}'::text[],updated_at=now() where id=rid and user_id=uid;
 update atlas_circle_private.posts set updated_at=now() where user_id=uid and reading_plan_id=rid;
 update atlas_circle_private.club_posts set updated_at=now() where user_id=uid and reading_plan_id=rid;
end $$;
