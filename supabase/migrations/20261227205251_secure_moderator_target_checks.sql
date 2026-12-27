create or replace function private.can_moderate_chat_member(p_target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    exists (
      select 1 from public.admins actor
      where actor.user_id = (select auth.uid()) and actor.role = 'owner'
    )
    or (
      exists (
        select 1 from public.admins actor
        where actor.user_id = (select auth.uid()) and actor.role = 'admin'
      )
      and not exists (
        select 1 from public.admins target
        where target.user_id = p_target and target.role in ('owner','admin')
      )
    );
$$;
revoke all on function private.can_moderate_chat_member(uuid) from public;
grant execute on function private.can_moderate_chat_member(uuid) to authenticated;

drop policy if exists "Room staff apply moderation" on public.chat_room_moderation;
create policy "Room staff apply moderation"
on public.chat_room_moderation for insert to authenticated
with check (
  created_by = (select auth.uid())
  and (select private.can_moderate_chat_member(user_id))
);

drop policy if exists "Room staff lift moderation" on public.chat_room_moderation;
create policy "Room staff lift moderation"
on public.chat_room_moderation for delete to authenticated
using (
  (select private.can_moderate_chat_member(user_id))
);