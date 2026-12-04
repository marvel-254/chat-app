-- Status media private bucket with signed URL access control
--
-- Creates a private bucket for status media and policies that allow:
-- - Owner to upload/manage their own status media
-- - Signed URL access for authorized viewers (enforced at application layer)
-- - No public read access (unlike avatars bucket)

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('status-media', 'status-media', false, 5242880, array['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Owner can upload their own status media (path: <uid>/<uuid>.<ext>)
create policy "Users upload own status media"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'status-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- Owner can update their own status media
create policy "Users update own status media"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'status-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'status-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- Owner can delete their own status media
create policy "Users delete own status media"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'status-media'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- Authorized viewers (and the owner) may read an object only while it backs
-- an active status whose audience includes them. This mirrors the statuses
-- SELECT policy; signed URLs still expire and are not publicly shareable.
create policy "Viewers read active status media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'status-media'
    and exists (
      select 1 from public.statuses s
      where s.media_path = storage.objects.name
        and s.expires_at > now()
        and (
          s.user_id = auth.uid()
          or s.privacy = 'everyone'
          or (s.privacy = 'contacts' and exists (
            select 1 from public.conversation_participants a
            join public.conversation_participants b using (conversation_id)
            where a.user_id = auth.uid() and b.user_id = s.user_id
          ))
          or (s.privacy = 'followers' and exists (
            select 1 from public.user_follows f
            where f.follower_id = auth.uid() and f.followed_id = s.user_id
          ))
          or (s.privacy = 'close_friends' and exists (
            select 1 from public.close_friend_members c
            where c.owner_id = s.user_id and c.friend_id = auth.uid()
          ))
        )
    )
  );
