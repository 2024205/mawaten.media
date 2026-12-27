drop policy if exists "Profiles visible by privacy settings" on public.chat_profiles;
create policy "Public member profiles are viewable"
on public.chat_profiles for select to anon, authenticated using (true);

create table if not exists public.chat_room_moderation (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.chat_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  action text not null check (action in ('mute','kick','ban')),
  expires_at timestamptz,
  reason text,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);
create index if not exists chat_room_moderation_active_idx on public.chat_room_moderation(room_id,user_id,created_at desc);
alter table public.chat_room_moderation enable row level security;
grant select, insert, delete on public.chat_room_moderation to authenticated;

create policy "Members see own room moderation"
on public.chat_room_moderation for select to authenticated
using (user_id = (select auth.uid()) or (select private.is_chat_staff()));

create policy "Room staff apply moderation"
on public.chat_room_moderation for insert to authenticated
with check (
  created_by = (select auth.uid())
  and (select private.is_chat_staff())
  and not exists (select 1 from public.admins t where t.user_id = chat_room_moderation.user_id and t.role = 'owner')
  and (
    exists (select 1 from public.admins a where a.user_id = (select auth.uid()) and a.role = 'owner')
    or not exists (select 1 from public.admins t where t.user_id = chat_room_moderation.user_id and t.role = 'admin')
  )
);

create policy "Room staff lift moderation"
on public.chat_room_moderation for delete to authenticated
using (
  (select private.is_chat_staff())
  and (
    exists (select 1 from public.admins a where a.user_id = (select auth.uid()) and a.role = 'owner')
    or not exists (select 1 from public.admins t where t.user_id = chat_room_moderation.user_id and t.role in ('owner','admin'))
  )
);

drop policy if exists "Members send messages to active public rooms" on public.chat_messages;
create policy "Members send messages to active public rooms"
on public.chat_messages for insert to authenticated
with check (
  visitor_id = ((select auth.uid()))::text
  and char_length(trim(nickname)) between 2 and 30
  and char_length(trim(body)) between 1 and 1500
  and exists (select 1 from public.chat_rooms r where r.id = chat_messages.room_id and r.is_active = true and r.is_public = true)
  and not exists (
    select 1 from public.chat_room_moderation m
    where m.room_id = chat_messages.room_id and m.user_id = (select auth.uid())
      and (m.expires_at is null or m.expires_at > now())
  )
);

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='chat_room_moderation') then
    alter publication supabase_realtime add table public.chat_room_moderation;
  end if;
end $$;