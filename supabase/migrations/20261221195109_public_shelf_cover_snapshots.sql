alter table public.atlas_public_shelf_books add column if not exists cover_data text not null default '' check (char_length(cover_data) <= 400000 and (cover_data = '' or cover_data ~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$'));
notify pgrst, 'reload schema';
