
alter table atlas_circle_private.post_comments add column reply_to uuid references atlas_circle_private.post_comments(id) on delete set null;
create index post_comments_reply_to_idx on atlas_circle_private.post_comments(reply_to);
create function atlas_circle_private.comment_add_reply(p_club uuid,p_post uuid,p_id uuid,p_body text,p_reply uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); rid uuid;
begin
 if uid is null or not atlas_circle_private.is_club_member(p_club,uid) or not exists(select 1 from atlas_circle_private.clubs where id=p_club and comments_enabled) or not exists(select 1 from atlas_circle_private.discussion_posts p where p.club_id=p_club and p.id=p_post and atlas_circle_private.is_club_member(p_club,p.user_id)) then raise exception 'Комментарии недоступны';end if;
 if p_id is null or char_length(btrim(coalesce(p_body,''))) not between 1 and 160 then raise exception 'Комментарий: от 1 до 160 символов';end if;
 if p_reply is not null and not exists(select 1 from atlas_circle_private.post_comments c where c.id=p_reply and c.club_id=p_club and c.post_id=p_post and atlas_circle_private.is_club_member(p_club,c.user_id)) then raise exception 'Комментарий для ответа недоступен';end if;
 insert into atlas_circle_private.post_comments(id,club_id,post_id,user_id,body,reply_to) values(p_id,p_club,p_post,uid,btrim(p_body),p_reply) on conflict(id) do nothing returning id into rid;
 if rid is null and exists(select 1 from atlas_circle_private.post_comments where id=p_id and club_id=p_club and post_id=p_post and user_id=uid and reply_to is not distinct from p_reply) then rid:=p_id;end if;
 return rid;
end $$;
create function public.atlas_comment_add_reply(p_club uuid,p_post uuid,p_id uuid,p_body text,p_reply uuid)
returns uuid language sql set search_path='' as $$select atlas_circle_private.comment_add_reply(p_club,p_post,p_id,p_body,p_reply)$$;
revoke all on function atlas_circle_private.comment_add_reply(uuid,uuid,uuid,text,uuid),public.atlas_comment_add_reply(uuid,uuid,uuid,text,uuid) from public,anon,authenticated;
grant execute on function atlas_circle_private.comment_add_reply(uuid,uuid,uuid,text,uuid),public.atlas_comment_add_reply(uuid,uuid,uuid,text,uuid) to authenticated;
do $$
declare s text; t text;
begin
 select pg_get_functiondef('atlas_circle_private.club_feed(uuid,timestamptz,uuid)'::regprocedure) into s;
 t:=replace(s,'cm.id,cm.user_id,cm.body,cm.created_at,','cm.id,cm.user_id,cm.body,cm.created_at,cm.reply_to,(select coalesce(nullif(btrim(rp.display_name),''''),''Участник'') from atlas_circle_private.post_comments rc left join public.atlas_profiles rp on rp.user_id=rc.user_id where rc.id=cm.reply_to and rc.club_id=cm.club_id and rc.post_id=cm.post_id and atlas_circle_private.is_club_member(cm.club_id,rc.user_id)) as reply_name,');
 if t=s then raise exception 'Feed patch missing';end if;execute t;
 select pg_get_functiondef('atlas_circle_private.notification_events()'::regprocedure) into s;
 t:=replace(s,'coalesce(nullif(btrim(pr.display_name),''''),''Участник'')||'' · ''||cl.name,','case when exists(select 1 from atlas_circle_private.post_comments rc where rc.id=cm.reply_to and rc.club_id=cm.club_id and rc.post_id=cm.post_id and rc.user_id=auth.uid()) then ''Ответ на твой комментарий · '' else ''Комментарий к твоей публикации · '' end||coalesce(nullif(btrim(pr.display_name),''''),''Участник'')||'' · ''||cl.name,');
 t:=replace(t,'p.user_id=auth.uid() and cm.user_id<>auth.uid()','(p.user_id=auth.uid() or exists(select 1 from atlas_circle_private.post_comments rc where rc.id=cm.reply_to and rc.club_id=cm.club_id and rc.post_id=cm.post_id and rc.user_id=auth.uid())) and cm.user_id<>auth.uid()');
 if t=s then raise exception 'Notification patch missing';end if;execute t;
 select pg_get_functiondef('public.atlas_push_claim()'::regprocedure) into s;
 t:=replace(s,'join atlas_circle_private.discussion_posts p on p.user_id=s.user_id','join atlas_circle_private.discussion_posts p on true');
 t:=replace(t,'where cm.user_id<>s.user_id and cm.created_at>','where (p.user_id=s.user_id or exists(select 1 from atlas_circle_private.post_comments rc where rc.id=cm.reply_to and rc.club_id=cm.club_id and rc.post_id=cm.post_id and rc.user_id=s.user_id)) and cm.user_id<>s.user_id and cm.created_at>');
 t:=replace(t,'and p.user_id=s.user_id and cm.created_at>','and (p.user_id=s.user_id or exists(select 1 from atlas_circle_private.post_comments rc where rc.id=cm.reply_to and rc.club_id=cm.club_id and rc.post_id=cm.post_id and rc.user_id=s.user_id)) and cm.user_id<>s.user_id and cm.created_at>');
 if t=s then raise exception 'Push patch missing';end if;execute t;
end $$;
