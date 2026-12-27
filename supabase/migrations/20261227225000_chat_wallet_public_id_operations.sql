create or replace function public.owner_credit_chat_wallet_by_public_id(
  p_target_public_id text,
  p_amount bigint,
  p_currency text default 'coins',
  p_memo text default ''
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare v_target uuid;
begin
  if not (select private.is_chat_owner()) then raise exception 'owner_only'; end if;
  select user_id into v_target from public.chat_profiles
  where public_id = upper(trim(p_target_public_id));
  if v_target is null then raise exception 'recipient_not_found'; end if;
  perform public.owner_credit_chat_wallet(v_target, p_amount, p_currency, p_memo);
end;
$function$;

create or replace function public.owner_set_agent_allowance_by_public_id(
  p_agent_public_id text,
  p_amount bigint,
  p_agency uuid default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare v_agent uuid;
begin
  if not (select private.is_chat_owner()) then raise exception 'owner_only'; end if;
  select user_id into v_agent from public.chat_profiles
  where public_id = upper(trim(p_agent_public_id));
  if v_agent is null then raise exception 'agent_not_found'; end if;
  perform public.owner_set_agent_allowance(v_agent, p_amount, p_agency);
end;
$function$;

create or replace function public.agent_send_chat_coins_by_public_id(
  p_target_public_id text,
  p_amount bigint
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare v_target uuid;
begin
  if (select auth.uid()) is null then raise exception 'authentication_required'; end if;
  select user_id into v_target from public.chat_profiles
  where public_id = upper(trim(p_target_public_id));
  if v_target is null then raise exception 'recipient_not_found'; end if;
  perform public.agent_send_chat_coins(v_target, p_amount);
end;
$function$;

revoke all on function public.owner_credit_chat_wallet_by_public_id(text,bigint,text,text) from public, anon;
revoke all on function public.owner_set_agent_allowance_by_public_id(text,bigint,uuid) from public, anon;
revoke all on function public.agent_send_chat_coins_by_public_id(text,bigint) from public, anon;
grant execute on function public.owner_credit_chat_wallet_by_public_id(text,bigint,text,text) to authenticated;
grant execute on function public.owner_set_agent_allowance_by_public_id(text,bigint,uuid) to authenticated;
grant execute on function public.agent_send_chat_coins_by_public_id(text,bigint) to authenticated;