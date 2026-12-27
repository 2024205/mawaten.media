-- Separate owner, supervisor, and agent privileges.
-- Owner-managed agent allowance is independent from the platform wallet.

create or replace function public.owner_manage_chat_agent_by_public_id(
  p_target_public_id text,
  p_allowance_coins bigint,
  p_is_active boolean default true
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_target uuid;
begin
  if not (select private.is_chat_owner()) then
    raise exception 'owner_only';
  end if;
  if p_allowance_coins is null or p_allowance_coins < 0 or p_allowance_coins > 1000000000 then
    raise exception 'invalid_agent_allowance';
  end if;
  select user_id into v_target
  from public.chat_profiles
  where public_id = upper(trim(p_target_public_id));
  if v_target is null then
    raise exception 'recipient_not_found';
  end if;
  insert into public.chat_agents(user_id, allowance_coins, is_active, appointed_by)
  values(v_target, p_allowance_coins, coalesce(p_is_active, true), (select auth.uid()))
  on conflict(user_id) do update
    set allowance_coins = excluded.allowance_coins,
        is_active = excluded.is_active,
        appointed_by = (select auth.uid());
end;
$$;

revoke all on function public.owner_manage_chat_agent_by_public_id(text,bigint,boolean) from public, anon;
grant execute on function public.owner_manage_chat_agent_by_public_id(text,bigint,boolean) to authenticated;

drop policy if exists "Permanent users only: agent transfers read" on public.chat_agent_transfers;
drop policy if exists "agents see own transfers" on public.chat_agent_transfers;
create policy "Agents read own transfers and owner reads all"
on public.chat_agent_transfers
for select to authenticated
using (agent_id = (select auth.uid()) or (select private.is_chat_owner()));

drop policy if exists "Permanent users only: agent records read" on public.chat_agents;
drop policy if exists "agents view own record" on public.chat_agents;
create policy "Agents read own record and owner reads all"
on public.chat_agents
for select to authenticated
using (user_id = (select auth.uid()) or (select private.is_chat_owner()));

drop policy if exists "Permanent users only: wallet ledger read" on public.chat_wallet_ledger;
drop policy if exists "wallet ledger visible to owner" on public.chat_wallet_ledger;
create policy "Wallet ledger visible to owner and account holder"
on public.chat_wallet_ledger
for select to authenticated
using (user_id = (select auth.uid()) or (select private.is_chat_owner()));

drop policy if exists "Permanent users only: wallet read" on public.chat_wallets;
drop policy if exists "Members read own wallet" on public.chat_wallets;
create policy "Wallet visible to owner and account holder"
on public.chat_wallets
for select to authenticated
using (user_id = (select auth.uid()) or (select private.is_chat_owner()));
