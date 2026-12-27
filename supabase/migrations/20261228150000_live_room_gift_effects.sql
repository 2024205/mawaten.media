-- Live room gift events for shared animations and sound.
create table if not exists public.chat_room_gift_events (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.chat_rooms(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  gift_id uuid not null references public.chat_gifts(id),
  gift_name text not null,
  gift_emoji text not null,
  coin_cost bigint not null check (coin_cost > 0),
  quantity integer not null default 1 check (quantity between 1 and 20),
  total_coins bigint not null check (total_coins > 0),
  created_at timestamptz not null default now()
);
create index if not exists chat_room_gift_events_room_created_idx
  on public.chat_room_gift_events(room_id, created_at desc);
alter table public.chat_room_gift_events enable row level security;
grant select on public.chat_room_gift_events to authenticated;
drop policy if exists "Room members read public gift effects" on public.chat_room_gift_events;
create policy "Room members read public gift effects" on public.chat_room_gift_events
for select to authenticated using (
  exists (select 1 from public.chat_rooms r
          where r.id=room_id and r.is_active=true and r.is_public=true)
);
drop policy if exists "Send gift event to occupied seat" on public.chat_room_gift_events;
create policy "Send gift event to occupied seat" on public.chat_room_gift_events
for insert to authenticated with check (
  sender_id=(select auth.uid())
  and (select private.is_permanent_chat_user())
  and exists (select 1 from public.chat_room_voice_seats s
              where s.room_id=chat_room_gift_events.room_id
                and s.user_id=chat_room_gift_events.recipient_id)
  and exists (select 1 from public.chat_rooms r
              where r.id=chat_room_gift_events.room_id
                and r.is_active=true and r.is_public=true)
);

create or replace function public.send_chat_gift_to_room_seat(
  p_recipient_public_id text,
  p_gift_id uuid,
  p_quantity integer default 1,
  p_room_id uuid default null
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_recipient uuid;
  v_sender uuid := (select auth.uid());
  v_gift_name text;
  v_gift_emoji text;
  v_unit_cost bigint;
  v_result jsonb;
begin
  if v_sender is null then raise exception 'authentication_required'; end if;
  if not (select private.is_permanent_chat_user()) then raise exception 'permanent_account_required'; end if;
  if p_room_id is null then raise exception 'room_required'; end if;
  select p.user_id into v_recipient
  from public.chat_profiles p
  where p.public_id=upper(trim(p_recipient_public_id));
  if v_recipient is null then raise exception 'recipient_not_found'; end if;
  if not exists (
    select 1 from public.chat_room_voice_seats s
    where s.room_id=p_room_id and s.user_id=v_recipient
  ) then
    raise exception 'recipient_must_be_seated_in_this_room';
  end if;
  select g.name,g.emoji,g.coin_cost into v_gift_name,v_gift_emoji,v_unit_cost
  from public.chat_gifts g where g.id=p_gift_id and g.is_active=true;
  if v_unit_cost is null then raise exception 'gift_not_available'; end if;
  v_result := public.send_chat_gift(p_recipient_public_id,p_gift_id,p_quantity);
  insert into public.chat_room_gift_events(
    room_id,sender_id,recipient_id,gift_id,gift_name,gift_emoji,
    coin_cost,quantity,total_coins
  ) values (
    p_room_id,v_sender,v_recipient,p_gift_id,v_gift_name,v_gift_emoji,
    v_unit_cost,p_quantity,v_unit_cost*p_quantity
  );
  return v_result || jsonb_build_object('room_id',p_room_id,'gift_emoji',v_gift_emoji);
end;
$function$;
revoke all on function public.send_chat_gift_to_room_seat(text,uuid,integer,uuid) from public;
grant execute on function public.send_chat_gift_to_room_seat(text,uuid,integer,uuid) to authenticated;

insert into public.chat_gifts(name,emoji,coin_cost,is_active,sort_order)
select v.name,v.emoji,v.cost,true,v.sort_order
from (values
  ('صاروخ','🚀',2500::bigint,70),
  ('ألعاب نارية','🎆',750::bigint,80),
  ('طائرة خاصة','✈️',5000::bigint,90),
  ('يخت فاخر','🛥️',10000::bigint,100),
  ('مجرة','🌌',25000::bigint,110),
  ('تاج ملكي','👑',1500::bigint,120),
  ('وردة ذهبية','🌹',100::bigint,130),
  ('قلب مضيء','💖',250::bigint,140)
) as v(name,emoji,cost,sort_order)
where not exists (select 1 from public.chat_gifts g where g.name=v.name);

do $$
begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname='supabase_realtime' and schemaname='public'
         and tablename='chat_room_gift_events'
     ) then
    alter publication supabase_realtime add table public.chat_room_gift_events;
  end if;
end $$;
