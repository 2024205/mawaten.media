create index if not exists chat_room_moderation_user_id_idx on public.chat_room_moderation(user_id);
create index if not exists chat_room_moderation_created_by_idx on public.chat_room_moderation(created_by);
create index if not exists chat_messages_room_id_idx on public.chat_messages(room_id);