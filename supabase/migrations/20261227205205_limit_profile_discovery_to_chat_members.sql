drop policy if exists "Public member profiles are viewable" on public.chat_profiles;
create policy "Public member profiles are viewable"
on public.chat_profiles for select to authenticated using (true);