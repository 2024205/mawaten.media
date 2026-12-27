-- Room guest seats: nine live seat slots per public room.
create table if not exists public.chat_room_voice_seats (
  room_id uuid not null references public.chat_rooms(id) on delete cascade,
  seat_number smallint not null check (seat_number between 1 and 9),
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (room_id, seat_number),
  unique (room_id, user_id)
);
alter table public.chat_room_voice_seats enable row level security;
grant select, insert, delete on public.chat_room_voice_seats to authenticated;
drop policy if exists "Members see occupied guest seats" on public.chat_room_voice_seats;
create policy "Members see occupied guest seats" on public.chat_room_voice_seats
for select to authenticated using (
  exists (select 1 from public.chat_rooms r where r.id=room_id and r.is_active=true and r.is_public=true)
);
drop policy if exists "Permanent members take guest seats" on public.chat_room_voice_seats;
create policy "Permanent members take guest seats" on public.chat_room_voice_seats
for insert to authenticated with check (
  user_id=(select auth.uid())
  and (select private.is_permanent_chat_user())
  and exists (select 1 from public.chat_rooms r where r.id=room_id and r.is_active=true and r.is_public=true)
);
drop policy if exists "Members leave own guest seats" on public.chat_room_voice_seats;
create policy "Members leave own guest seats" on public.chat_room_voice_seats
for delete to authenticated using (
  user_id=(select auth.uid()) or (select private.is_chat_staff())
);

create or replace function public.send_chat_gift_to_room_seat(
  p_recipient_public_id text,
  p_gift_id uuid,
  p_quantity integer default 1,
  p_room_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_recipient uuid;
begin
  if (select auth.uid()) is null then raise exception 'authentication_required'; end if;
  if not (select private.is_permanent_chat_user()) then raise exception 'permanent_account_required'; end if;
  if p_room_id is null then raise exception 'room_required'; end if;
  select user_id into v_recipient
  from public.chat_profiles
  where public_id=upper(trim(p_recipient_public_id));
  if v_recipient is null then raise exception 'recipient_not_found'; end if;
  if not exists (
    select 1 from public.chat_room_voice_seats s
    where s.room_id=p_room_id and s.user_id=v_recipient
  ) then
    raise exception 'recipient_must_be_seated_in_this_room';
  end if;
  return public.send_chat_gift(p_recipient_public_id,p_gift_id,p_quantity);
end;
$function$;
revoke all on function public.send_chat_gift_to_room_seat(text,uuid,integer,uuid) from public;
grant execute on function public.send_chat_gift_to_room_seat(text,uuid,integer,uuid) to authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname='supabase_realtime' and schemaname='public' and tablename='chat_room_voice_seats'
     ) then
    alter publication supabase_realtime add table public.chat_room_voice_seats;
  end if;
end $$;
