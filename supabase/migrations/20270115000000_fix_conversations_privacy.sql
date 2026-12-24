-- Fix get_conversations_for_user RPC to enforce privacy columns
drop policy if exists "conversations for user with privacy" on public.conversation_participants;
create policy "conversations for user with privacy"
  on public.conversation_participants for select to authenticated
  using (
    exists (
      select 1 from public.statuses s
      where s.user_id = conversation_participants.user_id
        and s.expires_at > now()
        and (
          -- Public statuses visible to everyone
          s.privacy = 'everyone'
          or
          -- Contacts statuses visible to conversation participants
          s.privacy = 'contacts'
          and exists (
            select 1 from public.conversation_participants cp
            where cp.conversation_id = conversation_participants.conversation_id
              and cp.user_id = auth.uid()
          )
          or
          -- Followers statuses visible to followers
          s.privacy = 'followers'
          and exists (
            select 1 from public.user_follows f
            where f.followed_id = s.user_id
              and f.follower_id = auth.uid()
          )
          or
          -- Close friends statuses visible to close friends
          s.privacy = 'close_friends'
          and exists (
            select 1 from public.close_friend_members c
            where c.owner_id = s.user_id
              and c.friend_id = auth.uid()
          )
        )
        and (
          -- Enforce photo_visibility from profiles
          exists (
            select 1 from public.profiles p
            where p.id = s.user_id
              and (p.photo_visibility = 'everyone'
                or (p.photo_visibility = 'contacts' and exists (
                  select 1 from public.conversation_participants cp2
                  where cp2.conversation_id = conversation_participants.conversation_id
                    and cp2.user_id = auth.uid()
                ))
                or (p.photo_visibility = 'followers' and exists (
                  select 1 from public.user_follows f
                  where f.followed_id = p.id and f.follower_id = auth.uid()
                ))
                or (p.photo_visibility = 'close_friends' and exists (
                  select 1 from public.close_friend_members c
                  where c.owner_id = p.id and c.friend_id = auth.uid()
                ))
              )
          )
          and
          -- Enforce status_visibility from profiles
          exists (
            select 1 from public.profiles p
            where p.id = s.user_id
              and (p.status_visibility = 'everyone'
                or (p.status_visibility = 'contacts' and exists (
                  select 1 from public.conversation_participants cp2
                  where cp2.conversation_id = conversation_participants.conversation_id
                    and cp2.user_id = auth.uid()
                ))
                or (p.status_visibility = 'followers' and exists (
                  select 1 from public.user_follows f
                  where f.followed_id = p.id and f.follower_id = auth.uid()
                ))
                or (p.status_visibility = 'close_friends' and exists (
                  select 1 from public.close_friend_members c
                  where c.owner_id = p.id and c.friend_id = auth.uid()
                ))
              )
          )
          and
          -- Enforce about_visibility from profiles
          exists (
            select 1 from public.profiles p
            where p.id = s.user_id
              and (p.about_visibility = 'everyone'
                or (p.about_visibility = 'contacts' and exists (
                  select 1 from public.conversation_participants cp2
                  where cp2.conversation_id = conversation_participants.conversation_id
                    and cp2.user_id = auth.uid()
                ))
                or (p.about_visibility = 'followers' and exists (
                  select 1 from public.user_follows f
                  where f.followed_id = p.id and f.follower_id = auth.uid()
                ))
                or (p.about_visibility = 'close_friends' and exists (
                  select 1 from public.close_friend_members c
                  where c.owner_id = p.id and c.friend_id = auth.uid()
                ))
              )
          )
        )
    )
  );