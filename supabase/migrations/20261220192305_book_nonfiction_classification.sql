
alter table public.atlas_books add column nonfiction boolean not null default false;
do $$
declare s text; t text;
begin
 select pg_get_functiondef('atlas_circle_private.reading_library_edit(text,uuid,text,text,text[],text,text,jsonb)'::regprocedure) into s;
 t:=replace(s,'''notes'',coalesce(p_details->>''notes'',''''))','''notes'',coalesce(p_details->>''notes'',''''),''nonfiction'',case when jsonb_typeof(p_details->''nonfiction'')=''boolean'' then (p_details->>''nonfiction'')::boolean else coalesce((select (details->>''nonfiction'')::boolean from atlas_circle_private.reading_library_details where user_id=uid and source=p_source and item_id=p_id),false) end)');
 if t=s then raise exception 'Missing reading details patch';end if;execute t;
end $$;
