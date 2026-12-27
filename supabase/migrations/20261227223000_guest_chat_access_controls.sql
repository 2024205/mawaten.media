-- Guest chat access: guests may join public rooms and send room messages,
-- but must not use private, social, wallet, agency, or support features.
create or replace function private.is_permanent_chat_user()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false;
$$;

grant execute on function private.is_permanent_chat_user() to authenticated;

create policy "Permanent users only: direct message read"
on public.chat_direct_messages as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: direct message send"
on public.chat_direct_messages as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: wallet read"
on public.chat_wallets as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: wallet ledger read"
on public.chat_wallet_ledger as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: backpack read"
on public.chat_backpack_items as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: notifications read"
on public.chat_notifications as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: notifications update"
on public.chat_notifications as restrictive for update to authenticated
using ((select private.is_permanent_chat_user()))
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: agencies read"
on public.chat_agencies as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: agent transfers read"
on public.chat_agent_transfers as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: agent records read"
on public.chat_agents as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: support tickets read"
on public.chat_support_tickets as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: support tickets create"
on public.chat_support_tickets as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: support tickets update"
on public.chat_support_tickets as restrictive for update to authenticated
using ((select private.is_permanent_chat_user()))
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: support replies read"
on public.chat_support_replies as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: support replies create"
on public.chat_support_replies as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: events read"
on public.chat_events as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: event participants read"
on public.chat_event_participants as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: event participants join"
on public.chat_event_participants as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: event participants leave"
on public.chat_event_participants as restrictive for delete to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: follows read"
on public.chat_follows as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: follow"
on public.chat_follows as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: unfollow"
on public.chat_follows as restrictive for delete to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: posts read"
on public.chat_posts as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: posts create"
on public.chat_posts as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: posts update"
on public.chat_posts as restrictive for update to authenticated
using ((select private.is_permanent_chat_user()))
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: post likes read"
on public.chat_post_likes as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: post likes create"
on public.chat_post_likes as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: post likes delete"
on public.chat_post_likes as restrictive for delete to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: post comments read"
on public.chat_post_comments as restrictive for select to authenticated
using ((select private.is_permanent_chat_user()));

create policy "Permanent users only: post comments create"
on public.chat_post_comments as restrictive for insert to authenticated
with check ((select private.is_permanent_chat_user()));

create policy "Permanent users only: post comments delete"
on public.chat_post_comments as restrictive for delete to authenticated
using ((select private.is_permanent_chat_user()));

create or replace function public.send_chat_coins_to_member(p_recipient_public_id text, p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_sender uuid := (select auth.uid());
  v_recipient uuid;
  v_balance bigint;
begin
  if v_sender is null then raise exception 'authentication_required'; end if;
  if not (select private.is_permanent_chat_user()) then raise exception 'permanent_account_required'; end if;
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

create or replace function public.send_chat_gift(p_recipient_public_id text, p_gift_id uuid, p_quantity integer default 1)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_sender uuid := (select auth.uid());
  v_recipient uuid;
  v_gift_name text;
  v_gift_emoji text;
  v_unit_cost bigint;
  v_total bigint;
  v_sender_coins bigint;
begin
  if v_sender is null then raise exception 'authentication_required'; end if;
  if not (select private.is_permanent_chat_user()) then raise exception 'permanent_account_required'; end if;
  if p_quantity is null or p_quantity < 1 or p_quantity > 20 then
    raise exception 'invalid_quantity';
  end if;
  if p_recipient_public_id is null or p_recipient_public_id !~ '^MW[A-F0-9]{8}$' then
    raise exception 'invalid_member_id';
  end if;

  select p.user_id into v_recipient
  from public.chat_profiles p
  where p.public_id = upper(trim(p_recipient_public_id));
  if v_recipient is null then raise exception 'recipient_not_found'; end if;
  if v_recipient = v_sender then raise exception 'cannot_gift_self'; end if;

  select g.name, g.emoji, g.coin_cost
    into v_gift_name, v_gift_emoji, v_unit_cost
  from public.chat_gifts g
  where g.id = p_gift_id and g.is_active = true;
  if v_unit_cost is null then raise exception 'gift_not_available'; end if;
  v_total := v_unit_cost * p_quantity;
  if v_total <= 0 or v_total > 100000000 then raise exception 'invalid_gift_cost'; end if;

  insert into public.chat_wallets(user_id)
  values (v_sender), (v_recipient)
  on conflict (user_id) do nothing;
  perform 1 from public.chat_wallets w
  where w.user_id in (v_sender, v_recipient)
  order by w.user_id for update;

  select w.coins into v_sender_coins
  from public.chat_wallets w
  where w.user_id = v_sender;
  if v_sender_coins < v_total then raise exception 'insufficient_coins'; end if;

  update public.chat_wallets
  set coins = coins - v_total, updated_at = now()
  where user_id = v_sender;
  update public.chat_wallets
  set coins = coins + v_total, updated_at = now()
  where user_id = v_recipient;

  insert into public.chat_wallet_ledger(user_id, actor_id, entry_type, amount, currency, reference_id, note)
  values
    (v_sender, v_sender, 'gift_sent', -v_total, 'coins', p_gift_id::text,
      'إرسال ' || v_gift_name || ' ' || v_gift_emoji || ' × ' || p_quantity),
    (v_recipient, v_sender, 'gift_received', v_total, 'coins', p_gift_id::text,
      'استلام ' || v_gift_name || ' ' || v_gift_emoji || ' × ' || p_quantity);

  insert into public.chat_backpack_items(user_id, item_type, item_code, item_name, quantity)
  values (v_recipient, 'gift', p_gift_id::text, v_gift_name || ' ' || v_gift_emoji, p_quantity);

  insert into public.chat_notifications(user_id, title, body, kind)
  values (v_recipient, 'وصلتك هدية جديدة', v_gift_name || ' ' || v_gift_emoji || ' × ' || p_quantity, 'gift');

  return jsonb_build_object(
    'success', true, 'gift_name', v_gift_name, 'quantity', p_quantity,
    'total_coins', v_total, 'recipient_public_id', upper(trim(p_recipient_public_id))
  );
end;
$function$;
