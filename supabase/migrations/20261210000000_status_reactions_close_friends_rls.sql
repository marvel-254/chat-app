-- Align status reaction RLS with close-friends visibility (#244)
-- The 20261216000000_status_reactions.sql migration omitted the 'close_friends'
-- audience from the read policy. This forward migration adds it.

drop policy if exists "Users read reactions on visible statuses" on public.status_reactions;
create policy "Users read reactions on visible statuses"
  on public.status_reactions for select to authenticated
  using (
    exists (
      select 1 from public.statuses s
      where s.id = status_id
        and s.expires_at > now()
        and (
          s.user_id = auth.uid()
          or s.privacy = 'everyone'
          or (
            s.privacy = 'contacts'
            and exists (
              select 1 from public.conversation_participants a
              join public.conversation_participants b using (conversation_id)
              where a.user_id = auth.uid() and b.user_id = s.user_id
            )
          )
          or (
            s.privacy = 'followers'
            and exists (
              select 1 from public.user_follows f
              where f.follower_id = auth.uid() and f.followed_id = s.user_id
            )
          )
          or (
            s.privacy = 'close_friends'
            and exists (
              select 1 from public.close_friend_members c
              where c.owner_id = s.user_id and c.friend_id = auth.uid()
            )
          )
        )
    )
  );
