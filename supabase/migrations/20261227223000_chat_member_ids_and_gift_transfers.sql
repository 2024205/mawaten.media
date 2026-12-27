-- Stable public member IDs and safe wallet-backed virtual gift transfers.
alter table public.chat_profiles
  add column if not exists public_id text
  not null default ('MW' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)));

create unique index if not exists chat_profiles_public_id_uidx
  on public.chat_profiles(public_id);

create or replace function public.send_chat_gift(
  p_recipient_public_id text,
  p_gift_id uuid,
  p_quantity integer default 1
)
returns jsonb
language plpgsql
security definer
set search_path = ''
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
  if v_sender is null then
    raise exception 'authentication_required';
  end if;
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

  perform 1
  from public.chat_wallets w
  where w.user_id in (v_sender, v_recipient)
  order by w.user_id
  for update;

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
    'success', true,
    'gift_name', v_gift_name,
    'quantity', p_quantity,
    'total_coins', v_total,
    'recipient_public_id', upper(trim(p_recipient_public_id))
  );
end;
$function$;

revoke all on function public.send_chat_gift(text, uuid, integer) from public, anon;
grant execute on function public.send_chat_gift(text, uuid, integer) to authenticated;
