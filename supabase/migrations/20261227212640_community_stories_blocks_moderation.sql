-- Community expansion: stories, shared YouTube room player, voice notes, blocks, room moderators and member tiers.
alter table public.chat_direct_messages
  add column if not exists message_type text not null default 'text',
  add column if not exists media_url text,
  add column if not exists duration_seconds integer;
alter table public.chat_direct_messages
  drop constraint if exists chat_direct_messages_message_type_check;
alter table public.chat_direct_messages
  add constraint chat_direct_messages_message_type_check
  check (message_type in ('text','audio'));

alter table public.chat_profiles
  add column if not exists membership_weeks integer not null default 0,
  add column if not exists membership_tier text not null default 'عضو جديد',
  add column if not exists vip_level integer not null default 0,\n  add column if not exists membership_override boolean not null default false;

create table if not exists public.chat_user_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(blocker_id,blocked_id),
  constraint chat_user_blocks_no_self check (blocker_id <> blocked_id)
);
alter table public.chat_user_blocks enable row level security;
grant select,insert,delete on public.chat_user_blocks to authenticated;
drop policy if exists "Members manage own blocks" on public.chat_user_blocks;
create policy "Members manage own blocks" on public.chat_user_blocks
for all to authenticated
using (blocker_id=(select auth.uid()))
with check (blocker_id=(select auth.uid()));

create or replace function private.is_chat_user_blocked(p_other uuid)
returns boolean
language sql stable security definer
set search_path=''
as $$
  select exists (
    select 1 from public.chat_user_blocks b
    where (b.blocker_id=(select auth.uid()) and b.blocked_id=p_other)
       or (b.blocker_id=p_other and b.blocked_id=(select auth.uid()))
  );
$$;
revoke all on function private.is_chat_user_blocked(uuid) from public;
grant execute on function private.is_chat_user_blocked(uuid) to authenticated;

drop policy if exists "Follow-enabled participants read direct messages" on public.chat_direct_messages;
create policy "Follow-enabled participants read direct messages" on public.chat_direct_messages
for select to authenticated
using (
  (sender_id=(select auth.uid()) or recipient_id=(select auth.uid()))
  and (select private.is_permanent_chat_user())
  and not (select private.is_chat_user_blocked(case when sender_id=(select auth.uid()) then recipient_id else sender_id end))
  and exists (
    select 1 from public.chat_follows f
    where (f.follower_id=chat_direct_messages.sender_id and f.followed_id=chat_direct_messages.recipient_id)
       or (f.follower_id=chat_direct_messages.recipient_id and f.followed_id=chat_direct_messages.sender_id)
  )
);
drop policy if exists "Only mutual followers can send direct messages" on public.chat_direct_messages;
create policy "Only mutual followers can send direct messages" on public.chat_direct_messages
for insert to authenticated
with check (
  sender_id=(select auth.uid()) and recipient_id<>sender_id
  and (select private.is_permanent_chat_user())
  and not (select private.is_chat_user_blocked(recipient_id))
  and exists(select 1 from public.chat_follows f where f.follower_id=(select auth.uid()) and f.followed_id=recipient_id)
  and exists(select 1 from public.chat_follows f where f.follower_id=recipient_id and f.followed_id=(select auth.uid()))
  and ((message_type='text' and length(trim(body)) between 1 and 2000)
    or (message_type='audio' and media_url is not null and duration_seconds between 1 and 120))
);

create table if not exists public.chat_stories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  media_type text not null check (media_type in ('image','video','audio')),
  media_url text not null,
  caption text not null default '',
  duration_seconds integer,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now()+interval '24 hours')
);
create index if not exists chat_stories_expiry_idx on public.chat_stories(expires_at desc);
alter table public.chat_stories enable row level security;
grant select,insert,delete on public.chat_stories to authenticated;
drop policy if exists "Active stories visible to members" on public.chat_stories;
create policy "Active stories visible to members" on public.chat_stories
for select to authenticated using (expires_at>now());
drop policy if exists "Members publish own stories" on public.chat_stories;
create policy "Members publish own stories" on public.chat_stories
for insert to authenticated with check (
  user_id=(select auth.uid()) and (select private.is_permanent_chat_user())
  and expires_at<=now()+interval '25 hours'
  and expires_at>now()
);
drop policy if exists "Members remove own stories" on public.chat_stories;
create policy "Members remove own stories" on public.chat_stories
for delete to authenticated using (user_id=(select auth.uid()));

create table if not exists public.chat_room_media_state (
  room_id uuid primary key references public.chat_rooms(id) on delete cascade,
  youtube_video_id text not null,
  title text not null default '',
  is_playing boolean not null default false,
  current_time_seconds numeric(10,2) not null default 0,
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now(),
  constraint chat_room_media_video_id check (youtube_video_id ~ '^[A-Za-z0-9_-]{11}$')
);
alter table public.chat_room_media_state enable row level security;
grant select,insert,update,delete on public.chat_room_media_state to authenticated;

create table if not exists public.chat_room_moderators (
  room_id uuid not null references public.chat_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  assigned_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  primary key(room_id,user_id)
);
alter table public.chat_room_moderators enable row level security;
grant select,insert,delete on public.chat_room_moderators to authenticated;

create or replace function private.is_room_moderator(p_room uuid)
returns boolean
language sql stable security definer
set search_path=''
as $$
  select exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin'))
      or exists(select 1 from public.chat_room_moderators m where m.room_id=p_room and m.user_id=(select auth.uid()));
$$;
revoke all on function private.is_room_moderator(uuid) from public;
grant execute on function private.is_room_moderator(uuid) to authenticated;

drop policy if exists "Members see room moderators" on public.chat_room_moderators;
create policy "Members see room moderators" on public.chat_room_moderators
for select to authenticated using (
  exists(select 1 from public.chat_rooms r where r.id=room_id and r.is_active=true and r.is_public=true)
);
drop policy if exists "Staff manage room moderators" on public.chat_room_moderators;
create policy "Staff manage room moderators" on public.chat_room_moderators
for all to authenticated
using (exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin')))
with check (exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin')));

drop policy if exists "Room media visible to members" on public.chat_room_media_state;
create policy "Room media visible to members" on public.chat_room_media_state
for select to authenticated using (
  exists(select 1 from public.chat_rooms r where r.id=room_id and r.is_active=true and r.is_public=true)
);
drop policy if exists "Room staff control shared media" on public.chat_room_media_state;
create policy "Room staff control shared media" on public.chat_room_media_state
for all to authenticated
using ((select private.is_room_moderator(room_id)))
with check ((select private.is_room_moderator(room_id)) and updated_by=(select auth.uid()));

create table if not exists public.chat_user_restrictions (
  id uuid primary key default gen_random_uuid(),
  target_user_id uuid not null references auth.users(id) on delete cascade,
  restriction_type text not null check (restriction_type in ('mute','ban')),
  reason text not null default '',
  expires_at timestamptz,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);
create index if not exists chat_user_restrictions_active_idx
  on public.chat_user_restrictions(target_user_id,restriction_type) where revoked_at is null;
alter table public.chat_user_restrictions enable row level security;
grant select on public.chat_user_restrictions to authenticated;
drop policy if exists "Members see own active restrictions" on public.chat_user_restrictions;
create policy "Members see own active restrictions" on public.chat_user_restrictions
for select to authenticated using (target_user_id=(select auth.uid()));
drop policy if exists "Staff see restrictions" on public.chat_user_restrictions;
create policy "Staff see restrictions" on public.chat_user_restrictions
for select to authenticated using (
  exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin'))
);

create or replace function private.enforce_chat_restrictions()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then return new; end if;
  if exists(select 1 from public.chat_user_restrictions r
    where r.target_user_id=v_uid and r.revoked_at is null
      and (r.expires_at is null or r.expires_at>now())
      and r.restriction_type='ban') then
    raise exception 'chat_account_banned';
  end if;
  if exists(select 1 from public.chat_user_restrictions r
    where r.target_user_id=v_uid and r.revoked_at is null
      and (r.expires_at is null or r.expires_at>now())
      and r.restriction_type='mute') then
    raise exception 'chat_account_muted';
  end if;
  return new;
end;
$$;
revoke all on function private.enforce_chat_restrictions() from public;
drop trigger if exists chat_messages_enforce_restrictions on public.chat_messages;
create trigger chat_messages_enforce_restrictions before insert on public.chat_messages
for each row execute function private.enforce_chat_restrictions();
drop trigger if exists chat_direct_messages_enforce_restrictions on public.chat_direct_messages;
create trigger chat_direct_messages_enforce_restrictions before insert on public.chat_direct_messages
for each row execute function private.enforce_chat_restrictions();

create or replace function public.refresh_my_chat_membership_tier()
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare v_uid uuid := (select auth.uid()); v_created timestamptz; v_weeks integer; v_tier text; v_vip integer; v_level integer; v_override boolean; v_existing_tier text;
begin
  if v_uid is null or not (select private.is_permanent_chat_user()) then raise exception 'permanent_account_required'; end if;
  select created_at,membership_override,membership_tier into v_created,v_override,v_existing_tier from public.chat_profiles where user_id=v_uid;
  if v_created is null then raise exception 'profile_not_found'; end if;
  v_weeks := greatest(0,floor(extract(epoch from (now()-v_created))/604800)::integer);
  v_tier := case when v_weeks>=8 then 'VIP 2' when v_weeks>=4 then 'VIP 1' when v_weeks>=3 then 'VIP' when v_weeks>=2 then 'المستوى الثاني' when v_weeks>=1 then 'المستوى الأول' else 'عضو جديد' end;
  v_vip := case when v_weeks>=8 then 2 when v_weeks>=4 then 1 else 0 end;
  v_level := greatest(1,least(1000,v_weeks));
  update public.chat_profiles set membership_weeks=v_weeks,membership_tier=v_tier,vip_level=greatest(vip_level,v_vip),level=greatest(level,v_level)
    where user_id=v_uid;
  return jsonb_build_object('weeks',v_weeks,'tier',v_tier,'vip_level',v_vip,'level',v_level);
end;
$$;
revoke all on function public.refresh_my_chat_membership_tier() from public;
grant execute on function public.refresh_my_chat_membership_tier() to authenticated;

-- Realtime events for stories/player use table changes; only publish new shared-media table.
do $$
begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='chat_stories') then
      alter publication supabase_realtime add table public.chat_stories;
    end if;
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='chat_room_media_state') then
      alter publication supabase_realtime add table public.chat_room_media_state;
    end if;
  end if;
end $$;

-- Permit the verified owner to upload profile/cover images on behalf of members.
drop policy if exists "Owner manages chat media for members" on storage.objects;
create policy "Owner manages chat media for members" on storage.objects
for all to authenticated
using (bucket_id='chat-media' and (select private.is_chat_owner()))
with check (bucket_id='chat-media' and (select private.is_chat_owner()));

-- Room moderators can mute temporarily and remove a member from a voice seat.
alter table public.chat_user_restrictions add column if not exists room_id uuid references public.chat_rooms(id) on delete cascade;
drop policy if exists "Members see own active restrictions" on public.chat_user_restrictions;
create policy "Members see own active restrictions" on public.chat_user_restrictions
for select to authenticated using (target_user_id=(select auth.uid()));
drop policy if exists "Staff see restrictions" on public.chat_user_restrictions;
create policy "Staff see restrictions" on public.chat_user_restrictions
for select to authenticated using (
  exists(select 1 from public.admins a where a.user_id=(select auth.uid()) and a.role in ('owner','admin'))
  or (room_id is not null and (select private.is_room_moderator(room_id)))
);
create or replace function private.enforce_chat_restrictions()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare v_uid uuid := (select auth.uid()); v_room uuid := null;
begin
  if v_uid is null then return new; end if;
  if TG_TABLE_NAME='chat_messages' then v_room := new.room_id; end if;
  if exists(select 1 from public.chat_user_restrictions r
    where r.target_user_id=v_uid and r.revoked_at is null
      and (r.expires_at is null or r.expires_at>now())
      and r.restriction_type='ban' and r.room_id is null) then
    raise exception 'chat_account_banned';
  end if;
  if exists(select 1 from public.chat_user_restrictions r
    where r.target_user_id=v_uid and r.revoked_at is null
      and (r.expires_at is null or r.expires_at>now())
      and r.restriction_type='mute'
      and (r.room_id is null or r.room_id=v_room)) then
    raise exception 'chat_account_muted';
  end if;
  return new;
end;
$$;
drop policy if exists "Members leave own guest seats" on public.chat_room_voice_seats;
create policy "Members leave own guest seats" on public.chat_room_voice_seats
for delete to authenticated
using (user_id=(select auth.uid()) or (select private.is_room_moderator(room_id)));

create or replace function public.moderate_chat_room_member(
  p_room_id uuid, p_target_user_id uuid, p_minutes integer default 10, p_reason text default ''
)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null or not (select private.is_room_moderator(p_room_id)) then raise exception 'room_moderator_required'; end if;
  if p_target_user_id=v_uid then raise exception 'cannot_moderate_self'; end if;
  if p_minutes<1 or p_minutes>1440 then raise exception 'invalid_mute_duration'; end if;
  insert into public.chat_user_restrictions(target_user_id,restriction_type,reason,expires_at,created_by,room_id)
  values(p_target_user_id,'mute',left(coalesce(p_reason,''),240),now()+make_interval(mins=>p_minutes),v_uid,p_room_id);
  delete from public.chat_room_voice_seats where room_id=p_room_id and user_id=p_target_user_id;
  return jsonb_build_object('success',true,'muted_minutes',p_minutes);
end;
$$;
revoke all on function public.moderate_chat_room_member(uuid,uuid,integer,text) from public;
grant execute on function public.moderate_chat_room_member(uuid,uuid,integer,text) to authenticated;
