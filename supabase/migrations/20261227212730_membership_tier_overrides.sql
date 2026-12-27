-- Correct the tenure ladder and preserve owner-assigned membership ranks.
create or replace function public.refresh_my_chat_membership_tier()
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_created timestamptz;
  v_weeks integer;
  v_tier text;
  v_vip integer;
  v_level integer;
  v_override boolean;
  v_existing_tier text;
begin
  if v_uid is null or not (select private.is_permanent_chat_user()) then
    raise exception 'permanent_account_required';
  end if;
  select created_at,membership_override,membership_tier
    into v_created,v_override,v_existing_tier
    from public.chat_profiles where user_id=v_uid;
  if v_created is null then raise exception 'profile_not_found'; end if;
  v_weeks := greatest(0,floor(extract(epoch from (now()-v_created))/604800)::integer);
  v_tier := case
    when v_weeks>=16 then 'VIP 4'
    when v_weeks>=12 then 'VIP 3'
    when v_weeks>=8 then 'VIP 2'
    when v_weeks>=4 then 'VIP 1'
    when v_weeks>=3 then 'VIP'
    when v_weeks>=2 then 'المستوى الثاني'
    when v_weeks>=1 then 'المستوى الأول'
    else 'عضو جديد'
  end;
  if coalesce(v_override,false) then v_tier := v_existing_tier; end if;
  v_vip := case
    when v_weeks>=16 then 4
    when v_weeks>=12 then 3
    when v_weeks>=8 then 2
    when v_weeks>=4 then 1
    else 0
  end;
  v_level := greatest(1,least(1000,v_weeks));
  update public.chat_profiles
    set membership_weeks=v_weeks,
        membership_tier=v_tier,
        vip_level=greatest(vip_level,v_vip),
        level=greatest(level,v_level)
    where user_id=v_uid;
  return jsonb_build_object('weeks',v_weeks,'tier',v_tier,'vip_level',v_vip,'level',v_level);
end;
$$;
revoke all on function public.refresh_my_chat_membership_tier() from public;
grant execute on function public.refresh_my_chat_membership_tier() to authenticated;
