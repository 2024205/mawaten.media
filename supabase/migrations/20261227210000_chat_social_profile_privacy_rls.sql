
-- Enforce private-profile visibility for social content.
drop policy if exists "Profiles visible to signed-in members" on public.chat_profiles;
create policy "Profiles visible by privacy settings" on public.chat_profiles
for select to authenticated
using (user_id=(select auth.uid()) or not is_private or (select private.is_chat_staff())
or exists(select 1 from public.chat_follows f where f.follower_id=(select auth.uid()) and f.followed_id=chat_profiles.user_id));
drop policy if exists "published profiles posts visible" on public.chat_posts;
create policy "Posts visible by profile privacy" on public.chat_posts
for select to authenticated
using (deleted_at is null and (user_id=(select auth.uid()) or (select private.is_chat_staff())
or exists(select 1 from public.chat_profiles pr where pr.user_id=chat_posts.user_id and
(not pr.is_private or exists(select 1 from public.chat_follows f where f.follower_id=(select auth.uid()) and f.followed_id=chat_posts.user_id)))));
drop policy if exists "post comments visible" on public.chat_post_comments;
create policy "Comments visible with post" on public.chat_post_comments for select to authenticated
using (exists(select 1 from public.chat_posts p where p.id=chat_post_comments.post_id));
drop policy if exists "users comment" on public.chat_post_comments;
create policy "Users comment on visible posts" on public.chat_post_comments for insert to authenticated
with check (user_id=(select auth.uid()) and exists(select 1 from public.chat_posts p where p.id=chat_post_comments.post_id));
drop policy if exists "post likes visible" on public.chat_post_likes;
create policy "Likes visible with post" on public.chat_post_likes for select to authenticated
using (exists(select 1 from public.chat_posts p where p.id=chat_post_likes.post_id));
drop policy if exists "users like posts" on public.chat_post_likes;
create policy "Users like visible posts" on public.chat_post_likes for insert to authenticated
with check (user_id=(select auth.uid()) and exists(select 1 from public.chat_posts p where p.id=chat_post_likes.post_id));
