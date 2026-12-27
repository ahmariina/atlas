-- Restrict automatic checks to the all-user reading club.
create function atlas_circle_private.discussion_has_profanity(v text)
returns boolean language sql immutable set search_path = '' as $filter$
 select (translate(lower(translate(normalize(coalesce(v,''),NFKC),chr(8203)||chr(8204)||chr(8205)||chr(65279),'')),'ёacehkmoptxy','еасенкмортху') ~ $rx$\m(?:бля(?:д[а-я]*|ть|т)?|(?:за|на|по|про|вы|у|до|пере|при|под|от|раз|ра|рас|в|с|из|о|об|не|ни|недо|без|бес)?пиз[дж][а-я]*|(?:а|о|на|по|ни|до|за|рас|раз|от|про|при|пере|вы|у|под|в|с|не|об|од)?ху(?:й[а-я]*|я[а-я]*|ю[а-я]*|и[а-я]*|е(?:[вмртсчпнлд][а-я]*)?)|(?:за|на|по|про|вы|у|до|пере|при|подъ|отъ|разъ|изъ|въ|съ|объ|под|от|раз|с|в|о|об|недо|не)?еб(?:[ауыелно][а-я]*|ись|ит[а-я]*|ишь|и|ти|т[а-я]*)?|(?:за|на|вы|по|про|с|у|от)?бляд[а-я]*|муда(?:к[а-я]*|ч[а-я]*)|мудил[а-я]*)\M$rx$ or lower(normalize(coalesce(v,''),NFKC)) ~ $en$\m(?:fuck(?:s|ed|ing|er|ers)?|motherfuck(?:er|ers|ing)?|shit(?:s|ty|ting)?|asshole(?:s)?)\M$en$ or lower(normalize(coalesce(v,''),NFKC)) ~ $mask$\m(?:х[*.•_]+[йяю]|п[*.•_]+зд[а-я]*|бл[*.•_]+(?:ть|дь)|[её][*.•_]+(?:ать|ан[а-я]*))\M$mask$)
$filter$;

create function atlas_circle_private.moderate_general_discussion()
returns trigger language plpgsql set search_path = '' as $trigger$
declare blocked boolean := false;
begin
 if new.club_id is distinct from '00000000-0000-4000-8000-000000000002'::uuid then
  return new;
 end if;
 if tg_table_name = 'club_posts' then
  if tg_op = 'INSERT' then
   blocked := atlas_circle_private.discussion_has_profanity(new.sticker) or atlas_circle_private.discussion_has_profanity(new.photo_body);
  else
   blocked := ((old.club_id is distinct from new.club_id or old.sticker is distinct from new.sticker) and atlas_circle_private.discussion_has_profanity(new.sticker))
      or ((old.club_id is distinct from new.club_id or old.photo_body is distinct from new.photo_body) and atlas_circle_private.discussion_has_profanity(new.photo_body));
  end if;
 else
  if tg_op = 'INSERT' then
   blocked := atlas_circle_private.discussion_has_profanity(new.body);
  else
   blocked := (old.club_id is distinct from new.club_id or old.body is distinct from new.body) and atlas_circle_private.discussion_has_profanity(new.body);
  end if;
 end if;
 if blocked then
  raise exception using errcode = 'P0001', message = 'В Книжной болталке нельзя использовать нецензурную лексику. Измени текст и попробуй снова.', detail = 'ATLAS_CLUB_PROFANITY';
 end if;
 return new;
end
$trigger$;

revoke all on function atlas_circle_private.discussion_has_profanity(text) from public, anon, authenticated;
revoke all on function atlas_circle_private.moderate_general_discussion() from public, anon, authenticated;

create trigger atlas_moderate_general_discussion before insert or update of club_id, sticker, photo_body on atlas_circle_private.club_posts
for each row execute function atlas_circle_private.moderate_general_discussion();
create trigger atlas_moderate_general_discussion before insert or update of club_id, body on atlas_circle_private.text_posts
for each row execute function atlas_circle_private.moderate_general_discussion();
create trigger atlas_moderate_general_discussion before insert or update of club_id, body on atlas_circle_private.post_comments
for each row execute function atlas_circle_private.moderate_general_discussion();
