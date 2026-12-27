-- Minimum table privileges for the social UI; RLS remains the row-level boundary.
grant select, insert, delete on public.chat_follows to authenticated;
grant select, insert, update on public.chat_posts to authenticated;
grant select, insert, delete on public.chat_post_likes to authenticated;
grant select, insert, delete on public.chat_post_comments to authenticated;
grant select, insert, update, delete on public.chat_agencies to authenticated;
grant select on public.chat_agents to authenticated;
grant select, insert, update, delete on public.chat_backpack_items to authenticated;
grant select, insert, update, delete on public.chat_events to authenticated;
grant select, insert, delete on public.chat_event_participants to authenticated;
grant select, insert, update on public.chat_support_tickets to authenticated;
grant select, insert on public.chat_support_replies to authenticated;
