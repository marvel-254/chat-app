-- Fix: the avatar-delete policy required array_length(storage.foldername(name), 1) = 1,
-- but the app uploads avatars as '<uid>/avatar-<uuid>.<ext>' (a TWO-segment path:
-- user folder + filename). The old predicate could never match real avatar objects,
-- so stale/replaced avatars could not be cleaned up and rolled-back uploads leaked
-- objects. Require exactly two segments where segment [1] is the user's id and the
-- filename matches the app's avatar naming, while excluding status media and other
-- users' files (their paths are '<uid>/status-...' or conversation scoped).
drop policy if exists "Users delete own profile avatars" on storage.objects;
create policy "Users delete own profile avatars"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'avatars'
    and array_length(storage.foldername(name), 1) = 2
    and (storage.foldername(name))[1] = auth.uid()::text
    and storage.filename(name) ~ '^avatar(-[0-9a-f-]{36})?\.(jpg|jpeg|png|webp|gif|heic|heif)$'
  );
