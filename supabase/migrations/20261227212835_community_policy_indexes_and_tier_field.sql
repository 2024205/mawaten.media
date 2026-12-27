-- Complete member tier override field and keep policies lean.
alter table public.chat_profiles
  add column if not exists membership_override boolean not null default false;

create index if not exists chat_user_blocks_blocked_id_idx on public.chat_user_blocks(blocked_id);
create index if not exists chat_user_restrictions_created_by_idx on public.chat_user_restrictions(created_by);
create index if not exists chat_user_restrictions_room_id_idx on public.chat_user_restrictions(room_id);
create index if not exists chat_room_moderators_user_id_idx on public.chat_room_moderators(user_id);
create index if not exists chat_room_moderators_assigned_by_idx on public.chat_room_moderators(assigned_by);
create index if not exists chat_stories_user_id_idx on public.chat_stories(user_id);
create index if not exists chat_room_media_state_updated_by_idx on public.chat_room_media_state(updated_by);

drop policy if exists "Room staff control shared media" on public.chat_room_media_state;
create policy "Room staff insert shared media" on public.chat_room_media_state
for insert to authenticated
with check ((select private.is_room_moderator(room_id)) and updated_by=(select auth.uid()));
create policy "Room staff update shared media" on public.chat_room_media_state
for update to authenticated
using ((select private.is_room_moderator(room_id)))
with check ((select private.is_room_moderator(room_id)) and updated_by=(select auth.uid()));
create policy "Room staff delete shared media" on public.chat_room_media_state
for delete to authenticated
using ((select private.is_room_moderator(room_id)));

drop policy if exists "Staff manage room moderators" on public.chat_room_moderators;
create policy "Staff assign room moderators" on public.chat_room_moderators
for insert to authenticated
with check (
  exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin'))
  and assigned_by=(select auth.uid())
);
create policy "Staff remove room moderators" on public.chat_room_moderators
for delete to authenticated
using (exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin')));

drop policy if exists "Members see own active restrictions" on public.chat_user_restrictions;
drop policy if exists "Staff see restrictions" on public.chat_user_restrictions;
create policy "Members and room staff read restrictions" on public.chat_user_restrictions
for select to authenticated using (
  target_user_id=(select auth.uid())
  or exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin'))
  or (room_id is not null and (select private.is_room_moderator(room_id)))
);
