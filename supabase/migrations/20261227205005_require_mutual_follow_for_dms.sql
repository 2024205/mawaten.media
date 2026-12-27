drop policy if exists "Only followed members can receive new direct messages" on public.chat_direct_messages;
create policy "Only mutual followers can send direct messages"
on public.chat_direct_messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and recipient_id <> sender_id
  and (select private.is_permanent_chat_user())
  and exists (
    select 1 from public.chat_follows f
    where f.follower_id = (select auth.uid()) and f.followed_id = chat_direct_messages.recipient_id
  )
  and exists (
    select 1 from public.chat_follows f
    where f.follower_id = chat_direct_messages.recipient_id and f.followed_id = (select auth.uid())
  )
);