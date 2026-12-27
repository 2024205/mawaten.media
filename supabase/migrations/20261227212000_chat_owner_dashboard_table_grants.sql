-- Grant table-level privileges required by the owner dashboard.
-- RLS policies restrict mutations to the owner role.
grant select, insert, update, delete on public.admins to authenticated;
grant select, insert, update, delete on public.chat_user_badges to authenticated;
grant select, insert, update, delete on public.chat_gifts to authenticated;
