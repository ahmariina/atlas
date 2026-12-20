
update atlas_circle_private.clubs set name='Клуб Марины, основательницы Atlas' where id='00000000-0000-4000-8000-000000000002';
do $$
declare s text; t text;
begin
 select pg_get_functiondef('atlas_circle_private.club_snapshot(uuid,integer)'::regprocedure) into s;
 t:=replace(s,'''member_count'',(select count(*) from atlas_circle_private.founder_subscriptions where active)','''member_count'',case when exists(select 1 from atlas_circle_private.clubs where id=p_club and owner_id=uid) then (select count(*) from atlas_circle_private.founder_subscriptions where active) else null end');
 if t=s then raise exception 'Founder count patch missing';end if;
 execute t;
end $$;
