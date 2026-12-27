create or replace function public.send_chat_coins_to_member(
  p_recipient_public_id text,
  p_amount bigint
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_sender uuid := (select auth.uid());
  v_recipient uuid;
  v_balance bigint;
begin
  if v_sender is null then raise exception 'authentication_required'; end if;
  if p_amount is null or p_amount < 1 or p_amount > 10000000 then
    raise exception 'invalid_amount';
  end if;
  if p_recipient_public_id is null or p_recipient_public_id !~ '^MW[A-F0-9]{8}$' then
    raise exception 'invalid_member_id';
  end if;
  select user_id into v_recipient from public.chat_profiles
  where public_id = upper(trim(p_recipient_public_id));
  if v_recipient is null then raise exception 'recipient_not_found'; end if;
  if v_recipient = v_sender then raise exception 'cannot_transfer_to_self'; end if;

  insert into public.chat_wallets(user_id) values(v_sender),(v_recipient)
  on conflict(user_id) do nothing;
  perform 1 from public.chat_wallets w
  where w.user_id in (v_sender,v_recipient)
  order by w.user_id for update;

  select coins into v_balance from public.chat_wallets where user_id=v_sender;
  if v_balance < p_amount then raise exception 'insufficient_coins'; end if;

  update public.chat_wallets set coins=coins-p_amount,updated_at=now() where user_id=v_sender;
  update public.chat_wallets set coins=coins+p_amount,updated_at=now() where user_id=v_recipient;

  insert into public.chat_wallet_ledger(user_id,actor_id,entry_type,amount,currency,note)
  values
    (v_sender,v_sender,'member_transfer_sent',-p_amount,'coins','تحويل رصيد إلى عضو'),
    (v_recipient,v_sender,'member_transfer_received',p_amount,'coins','استلام رصيد من عضو');

  insert into public.chat_notifications(user_id,title,body,kind)
  values(v_recipient,'وصلك رصيد جديد',p_amount::text || ' Coins','wallet');

  return jsonb_build_object('success',true,'amount',p_amount,'recipient_public_id',upper(trim(p_recipient_public_id)));
end;
$function$;

revoke all on function public.send_chat_coins_to_member(text,bigint) from public, anon;
grant execute on function public.send_chat_coins_to_member(text,bigint) to authenticated;