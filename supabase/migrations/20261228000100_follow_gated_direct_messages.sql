-- Require a directed follow before a member can start a direct conversation.
-- A conversation remains readable by both participants once either participant has followed the other.
drop policy if exists "Members send direct messages" on public.chat_direct_messages;
drop policy if exists "Participants read direct messages" on public.chat_direct_messages;
drop policy if exists "Permanent users only: direct message read" on public.chat_direct_messages;
drop policy if exists "Permanent users only: direct message send" on public.chat_direct_messages;

create policy "Follow-enabled participants read direct messages"
on public.chat_direct_messages
for select
to authenticated
using (
  (sender_id = (select auth.uid()) or recipient_id = (select auth.uid()))
  and (select private.is_permanent_chat_user())
  and exists (
    select 1
    from public.chat_follows f
    where (f.follower_id = chat_direct_messages.sender_id and f.followed_id = chat_direct_messages.recipient_id)
       or (f.follower_id = chat_direct_messages.recipient_id and f.followed_id = chat_direct_messages.sender_id)
  )
);

create policy "Only followed members can receive new direct messages"
on public.chat_direct_messages
for insert
to authenticated
with check (
  sender_id = (select auth.uid())
  and recipient_id <> sender_id
  and (select private.is_permanent_chat_user())
  and exists (
    select 1
    from public.chat_follows f
    where f.follower_id = (select auth.uid())
      and f.followed_id = chat_direct_messages.recipient_id
  )
);
