-- Mawaten social app foundation (applied to Supabase project sfomyyvfxyvzsbmecqob)
-- Profile enhancements
alter table public.chat_profiles add column if not exists cover_url text,
 add column if not exists level integer not null default 1 check(level>=1),
 add column if not exists experience_points bigint not null default 0 check(experience_points>=0),
 add column if not exists profile_theme text not null default 'classic',
 add column if not exists is_private boolean not null default false;

create table if not exists public.chat_follows(
 follower_id uuid not null references auth.users(id) on delete cascade,
 followed_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(follower_id,followed_id), check(follower_id<>followed_id));
create index if not exists chat_follows_followed_idx on public.chat_follows(followed_id);

create table if not exists public.chat_posts(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 body text not null default '' check(char_length(body)<=3000), media_url text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), deleted_at timestamptz);
create index if not exists chat_posts_user_created_idx on public.chat_posts(user_id,created_at desc);
create table if not exists public.chat_post_likes(
 post_id uuid not null references public.chat_posts(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(), primary key(post_id,user_id));
create table if not exists public.chat_post_comments(
 id uuid primary key default gen_random_uuid(), post_id uuid not null references public.chat_posts(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 body text not null check(char_length(body) between 1 and 1200), created_at timestamptz not null default now());

create table if not exists public.chat_agencies(
 id uuid primary key default gen_random_uuid(), name text not null check(char_length(name) between 2 and 80),
 owner_user_id uuid not null references auth.users(id), description text not null default '',
 is_active boolean not null default true, created_at timestamptz not null default now());
create table if not exists public.chat_agents(
 user_id uuid primary key references auth.users(id) on delete cascade,
 agency_id uuid references public.chat_agencies(id) on delete set null,
 allowance_coins bigint not null default 0 check(allowance_coins>=0),
 is_active boolean not null default true, appointed_by uuid not null references auth.users(id),
 created_at timestamptz not null default now());
create table if not exists public.chat_agent_transfers(
 id uuid primary key default gen_random_uuid(), agent_id uuid not null references auth.users(id),
 recipient_id uuid not null references auth.users(id), amount bigint not null check(amount>0),
 created_at timestamptz not null default now());
create table if not exists public.chat_backpack_items(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 item_type text not null check(item_type in ('gift','badge','frame','effect','other')),
 item_code text not null, item_name text not null, quantity integer not null default 1 check(quantity>=0),
 expires_at timestamptz, created_at timestamptz not null default now());
create table if not exists public.chat_events(
 id uuid primary key default gen_random_uuid(), title text not null check(char_length(title) between 2 and 120),
 description text not null default '', starts_at timestamptz not null, ends_at timestamptz,
 banner_url text, status text not null default 'draft' check(status in ('draft','published','cancelled','completed')),
 created_by uuid not null references auth.users(id), created_at timestamptz not null default now());
create table if not exists public.chat_event_participants(
 event_id uuid not null references public.chat_events(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 joined_at timestamptz not null default now(), primary key(event_id,user_id));
create table if not exists public.chat_support_tickets(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 subject text not null check(char_length(subject) between 3 and 120),
 body text not null check(char_length(body) between 5 and 3000),
 status text not null default 'open' check(status in ('open','in_progress','resolved','closed')),
 assigned_to uuid references auth.users(id), created_at timestamptz not null default now(),
 updated_at timestamptz not null default now());
create table if not exists public.chat_support_replies(
 id uuid primary key default gen_random_uuid(), ticket_id uuid not null references public.chat_support_tickets(id) on delete cascade,
 user_id uuid not null references auth.users(id), body text not null check(char_length(body) between 1 and 3000),
 created_at timestamptz not null default now());

alter table public.chat_wallet_ledger add column if not exists actor_id uuid references auth.users(id);
alter table public.chat_wallet_ledger add column if not exists currency text not null default 'coins' check(currency in ('coins','diamonds'));
alter table public.chat_wallet_ledger add column if not exists note text not null default '';

-- All writes to wallets go through security-definer RPCs; never accept client-side wallet edits.
create or replace function public.owner_credit_chat_wallet(target_user uuid, amount bigint, currency_name text default 'coins', memo text default '')
returns void language plpgsql security definer set search_path='' as $$
begin
 if not (select private.is_chat_owner()) then raise exception 'owner_only'; end if;
 if amount<=0 or amount>1000000000 then raise exception 'invalid_amount'; end if;
 if currency_name not in ('coins','diamonds') then raise exception 'invalid_currency'; end if;
 insert into public.chat_wallets(user_id) values(target_user) on conflict(user_id) do nothing;
 if currency_name='coins' then update public.chat_wallets set coins=coins+amount,updated_at=now() where user_id=target_user;
 else update public.chat_wallets set diamonds=diamonds+amount,updated_at=now() where user_id=target_user; end if;
 insert into public.chat_wallet_ledger(user_id,actor_id,entry_type,amount,currency,note)
 values(target_user,(select auth.uid()),'owner_credit',amount,currency_name,left(memo,300));
end $$;
revoke all on function public.owner_credit_chat_wallet(uuid,bigint,text,text) from public,anon;
grant execute on function public.owner_credit_chat_wallet(uuid,bigint,text,text) to authenticated;

create or replace function public.owner_set_agent_allowance(agent_user uuid, amount bigint, agency uuid default null)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not (select private.is_chat_owner()) then raise exception 'owner_only'; end if;
 if amount<0 or amount>1000000000 then raise exception 'invalid_allowance'; end if;
 if not exists(select 1 from auth.users where id=agent_user) then raise exception 'user_not_found'; end if;
 insert into public.chat_agents(user_id,agency_id,allowance_coins,is_active,appointed_by)
 values(agent_user,agency,amount,true,(select auth.uid()))
 on conflict(user_id) do update set agency_id=excluded.agency_id,allowance_coins=excluded.allowance_coins,is_active=true,appointed_by=excluded.appointed_by;
end $$;
revoke all on function public.owner_set_agent_allowance(uuid,bigint,uuid) from public,anon;
grant execute on function public.owner_set_agent_allowance(uuid,bigint,uuid) to authenticated;

create or replace function public.agent_send_chat_coins(target_user uuid, amount bigint)
returns void language plpgsql security definer set search_path='' as $$
declare available bigint;
begin
 if (select auth.uid()) is null then raise exception 'authentication_required'; end if;
 if amount<=0 or amount>10000000 then raise exception 'invalid_amount'; end if;
 select allowance_coins into available from public.chat_agents where user_id=(select auth.uid()) and is_active=true for update;
 if available is null or available<amount then raise exception 'insufficient_agent_allowance'; end if;
 update public.chat_agents set allowance_coins=allowance_coins-amount where user_id=(select auth.uid());
 insert into public.chat_wallets(user_id) values(target_user) on conflict(user_id) do nothing;
 update public.chat_wallets set coins=coins+amount,updated_at=now() where user_id=target_user;
 insert into public.chat_agent_transfers(agent_id,recipient_id,amount) values((select auth.uid()),target_user,amount);
 insert into public.chat_wallet_ledger(user_id,actor_id,entry_type,amount,currency,note)
 values(target_user,(select auth.uid()),'agent_transfer',amount,'coins','تحويل رصيد من وكيل');
end $$;
revoke all on function public.agent_send_chat_coins(uuid,bigint) from public,anon;
grant execute on function public.agent_send_chat_coins(uuid,bigint) to authenticated;

-- Public read-only media; authenticated uploads are restricted to each user's own UUID folder.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('chat-media','chat-media',true,5242880,array['image/jpeg','image/png','image/webp','image/gif'])
on conflict(id) do nothing;
