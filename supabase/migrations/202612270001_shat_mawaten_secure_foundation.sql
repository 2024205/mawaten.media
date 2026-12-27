-- Shat Mawaten: secure authenticated community foundation
-- Apply only after reviewing this migration and enabling the intended Supabase Auth provider.

begin;

-- Profiles are linked to Supabase Auth; clients can only edit their own profile.
create table if not exists public.chat_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (char_length(trim(username)) between 3 and 24),
  display_name text not null check (char_length(trim(display_name)) between 2 and 40),
  bio text not null default '' check (char_length(bio) <= 280),
  avatar_url text,
  country text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.chat_profiles enable row level security;
drop policy if exists "Profiles visible to signed-in members" on public.chat_profiles;
create policy "Profiles visible to signed-in members" on public.chat_profiles
  for select to authenticated using (true);
drop policy if exists "Members create own profile" on public.chat_profiles;
create policy "Members create own profile" on public.chat_profiles
  for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "Members update own profile" on public.chat_profiles;
create policy "Members update own profile" on public.chat_profiles
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Private messages: only sender and recipient can read; only sender can create.
create table if not exists public.chat_direct_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 2000),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  constraint direct_message_not_self check (sender_id <> recipient_id)
);
create index if not exists chat_direct_messages_pair_created_idx
  on public.chat_direct_messages (sender_id, recipient_id, created_at desc);
create index if not exists chat_direct_messages_recipient_created_idx
  on public.chat_direct_messages (recipient_id, created_at desc);
alter table public.chat_direct_messages enable row level security;
drop policy if exists "Participants read direct messages" on public.chat_direct_messages;
create policy "Participants read direct messages" on public.chat_direct_messages
  for select to authenticated
  using ((select auth.uid()) = sender_id or (select auth.uid()) = recipient_id);
drop policy if exists "Members send direct messages" on public.chat_direct_messages;
create policy "Members send direct messages" on public.chat_direct_messages
  for insert to authenticated
  with check ((select auth.uid()) = sender_id);


-- Private notifications.
create table if not exists public.chat_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) <= 120),
  body text not null default '' check (char_length(body) <= 500),
  kind text not null default 'system',
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists chat_notifications_user_created_idx
  on public.chat_notifications (user_id, created_at desc);
alter table public.chat_notifications enable row level security;
drop policy if exists "Members read own notifications" on public.chat_notifications;
create policy "Members read own notifications" on public.chat_notifications
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Members update own notifications" on public.chat_notifications;
create policy "Members update own notifications" on public.chat_notifications
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Wallets and ledger are deliberately read-only to clients. Credits must be issued
-- by a verified server-side payment/gift workflow, never by browser JavaScript.
create table if not exists public.chat_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  coins bigint not null default 0 check (coins >= 0),
  diamonds bigint not null default 0 check (diamonds >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.chat_wallet_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  entry_type text not null,
  amount bigint not null check (amount <> 0),
  reference_id text,
  created_at timestamptz not null default now()
);
create index if not exists chat_wallet_ledger_user_created_idx
  on public.chat_wallet_ledger (user_id, created_at desc);
alter table public.chat_wallets enable row level security;
alter table public.chat_wallet_ledger enable row level security;
drop policy if exists "Members read own wallet" on public.chat_wallets;
create policy "Members read own wallet" on public.chat_wallets
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Members read own wallet ledger" on public.chat_wallet_ledger;
create policy "Members read own wallet ledger" on public.chat_wallet_ledger
  for select to authenticated using ((select auth.uid()) = user_id);

-- Gift catalogue and earned badges are controlled by administrators.
create table if not exists public.chat_gifts (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  emoji text not null default '🎁',
  coin_cost bigint not null check (coin_cost > 0),
  is_active boolean not null default true,
  sort_order integer not null default 0
);
alter table public.chat_gifts enable row level security;
drop policy if exists "Members view active gifts" on public.chat_gifts;
create policy "Members view active gifts" on public.chat_gifts
  for select to authenticated using (is_active = true);

create table if not exists public.chat_user_badges (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  badge_code text not null,
  label text not null,
  awarded_at timestamptz not null default now(),
  awarded_by uuid references auth.users(id),
  unique (user_id, badge_code)
);
alter table public.chat_user_badges enable row level security;
drop policy if exists "Members view earned badges" on public.chat_user_badges;
create policy "Members view earned badges" on public.chat_user_badges
  for select to authenticated using (true);

-- Replace anonymous posting with authenticated posting. Anonymous visitors may
-- still view public rooms/messages, but cannot publish messages or truncate tables.
drop policy if exists "Visitors send messages to active public rooms" on public.chat_messages;
drop policy if exists "Members send messages to active public rooms" on public.chat_messages;
create policy "Members send messages to active public rooms" on public.chat_messages
  for insert to authenticated
  with check (
    visitor_id = (select auth.uid())::text
    and char_length(trim(nickname)) between 2 and 30
    and char_length(trim(body)) between 1 and 1500
    and exists (
      select 1 from public.chat_rooms r
      where r.id = room_id and r.is_active = true and r.is_public = true
    )
  );

-- Least-privilege table grants. RLS remains the row-level authorization layer.
revoke all on public.chat_profiles from anon;
grant select, insert, update on public.chat_profiles to authenticated;
revoke all on public.chat_direct_messages from anon;
grant select, insert on public.chat_direct_messages to authenticated;
revoke all on public.chat_notifications from anon;
grant select on public.chat_notifications to authenticated;
revoke all on public.chat_wallets from anon;
grant select on public.chat_wallets to authenticated;
revoke all on public.chat_wallet_ledger from anon;
grant select on public.chat_wallet_ledger to authenticated;
revoke all on public.chat_gifts from anon;
grant select on public.chat_gifts to authenticated;
revoke all on public.chat_user_badges from anon;
grant select on public.chat_user_badges to authenticated;

revoke insert, update, delete, truncate, references, trigger on public.chat_messages from anon;
grant select on public.chat_messages to anon, authenticated;
grant insert, update on public.chat_messages to authenticated;
revoke insert, update, delete, truncate, references, trigger on public.chat_rooms from anon;
grant select on public.chat_rooms to anon, authenticated;
grant select, insert, update, delete on public.chat_rooms to authenticated;

-- Realtime subscriptions for authenticated private conversations.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'chat_direct_messages'
  ) then
    execute 'alter publication supabase_realtime add table public.chat_direct_messages';
  end if;
end $$;

commit;
