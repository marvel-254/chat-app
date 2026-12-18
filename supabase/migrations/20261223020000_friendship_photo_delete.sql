-- Allow either friend in a timeline conversation to remove a shared photo.
--
-- The table RLS policy intentionally limits direct access to the owner. The
-- timeline delete action must work for both participants, so the row delete
-- goes through this SECURITY DEFINER RPC, which returns the storage path for
-- the caller to clean up with its own storage credentials.

create or replace function public.delete_friendship_photo(
  p_photo_id uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid := auth.uid();
  v_conversation_id uuid;
  v_object_path text;
begin
  if v_owner is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  select conversation_id, object_path
    into v_conversation_id, v_object_path
    from public.friendship_photos
   where id = p_photo_id
   for update;

  if not found then
    raise exception 'Friendship photo not found' using errcode = 'P0002';
  end if;

  if not exists (
    select 1
      from public.conversation_participants
     where conversation_id = v_conversation_id
       and user_id = v_owner
  ) then
    raise exception 'Not a participant in this friendship'
      using errcode = '42501';
  end if;

  delete from public.friendship_photos where id = p_photo_id;
  return v_object_path;
end;
$$;

revoke all on function public.delete_friendship_photo(uuid) from public, anon;
grant execute on function public.delete_friendship_photo(uuid) to authenticated;
