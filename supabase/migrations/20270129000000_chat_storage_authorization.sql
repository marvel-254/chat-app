-- Chat attachment authorization and least-privilege table grants.
--
-- Conversation membership alone is not enough for a direct-message request:
-- the recipient must accept before sharing files, while the original sender
-- may still attach the first message. Blocks and declined requests deny both
-- sides. Group and legacy conversations retain their existing behavior.

-- Some production environments have an applied migration record for the old
-- edit_history migration but no table (for example after a manual rollback or
-- restore). Restore that existing client contract before tightening privileges.
-- The policies are deliberately the same participant-read/sender-insert rules
-- as 20261113000001_edit_history.sql.
create table if not exists public.message_edit_history (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages(id) on delete cascade,
  previous_content text not null,
  new_content text not null,
  edited_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
alter table public.message_edit_history enable row level security;
drop policy if exists "View edit history" on public.message_edit_history;
create policy "View edit history" on public.message_edit_history
  for select to authenticated
using (
    exists (
      select 1 from public.messages m
      join public.conversation_participants cp
        on cp.conversation_id = m.conversation_id
      where m.id = message_edit_history.message_id
        and cp.user_id = auth.uid()
    )
  );
drop policy if exists "Create edit history" on public.message_edit_history;
create policy "Create edit history" on public.message_edit_history
  for insert to authenticated
  with check (
    exists (
      select 1 from public.messages m
      where m.id = message_edit_history.message_id
        and m.sender_id = auth.uid()
    )
  );
create index if not exists idx_message_edit_history_message_id
  on public.message_edit_history(message_id, edited_at desc);

create or replace function public.can_share_conversation_files(
  p_conversation_id text
)
returns boolean
language plpgsql
stable security definer
set search_path = ''
as $$
declare
  v_conversation_id uuid;
begin
  -- Storage object paths are text. Reject malformed identifiers before casting
  -- so a crafted object key cannot turn an authorization check into an error.
  if p_conversation_id is null
     or p_conversation_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return false;
  end if;
  v_conversation_id := p_conversation_id::uuid;

  return auth.uid() is not null
    and exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = v_conversation_id
        and cp.user_id = auth.uid()
    )
    and (
      not public.is_direct_message_conversation(v_conversation_id)
      or (
        not exists (
          select 1 from public.dm_message_requests r
          where r.conversation_id = v_conversation_id
            and (
              r.status = 'declined'
              or (r.status = 'pending' and r.recipient_id = auth.uid())
            )
        )
        and not exists (
          select 1 from public.conversation_participants cp
          join public.blocked_users b
            on (b.blocker_id = auth.uid() and b.blocked_id = cp.user_id)
            or (b.blocked_id = auth.uid() and b.blocker_id = cp.user_id)
          where cp.conversation_id = v_conversation_id
            and cp.user_id <> auth.uid()
        )
      )
    );
end;
$$;
revoke all on function public.can_share_conversation_files(text)
  from public, anon;
grant execute on function public.can_share_conversation_files(text)
  to authenticated, service_role;

-- Signed URLs and uploads use the same DM request/block rules as message
-- inserts. The sender can upload the first attachment while a request is
-- pending; the recipient cannot until the request is accepted.
drop policy if exists "Conversation members read shared files" on storage.objects;
create policy "Conversation members read shared files"
  on storage.objects for select to authenticated
using (
  bucket_id = 'chat-files'
  and public.can_share_conversation_files((storage.foldername(name))[1])
);

drop policy if exists "Conversation members upload shared files" on storage.objects;
create policy "Conversation members upload shared files"
  on storage.objects for insert to authenticated
with check (
  bucket_id = 'chat-files'
  and (storage.foldername(name))[2] = auth.uid()::text
  and public.can_share_conversation_files((storage.foldername(name))[1])
);

-- Timeline photo deletion is also a file-sharing operation. Keep the existing
-- participant check and add the request/block-aware capability.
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
    select 1 from public.conversation_participants
    where conversation_id = v_conversation_id and user_id = v_owner
  ) then
    raise exception 'Not a participant in this friendship'
      using errcode = '42501';
  end if;
  if not public.can_share_conversation_files(v_conversation_id::text) then
    raise exception 'Not allowed to share files in this conversation'
      using errcode = '42501';
  end if;

  delete from public.friendship_photos where id = p_photo_id;
  return v_object_path;
end;
$$;
revoke all on function public.delete_friendship_photo(uuid) from public, anon;
grant execute on function public.delete_friendship_photo(uuid) to authenticated;

-- PostgREST roles do not need administrative table privileges. Keep only the
-- DML used by the Flutter client; security-definer RPCs continue to perform
-- participant and conversation mutations as their owner.
revoke all on public.conversations, public.conversation_participants,
  public.messages, public.scheduled_messages, public.message_hides,
  public.message_edit_history, public.message_reads,
  public.dm_message_requests
from public, anon, authenticated;

grant select on public.conversations to authenticated;
grant select on public.conversation_participants to authenticated;
grant select, insert, update, delete on public.messages to authenticated;
grant select, insert, delete on public.scheduled_messages to authenticated;
grant select, insert, update, delete on public.message_hides to authenticated;
grant select, insert on public.message_edit_history to authenticated;
grant select, insert, delete on public.message_reads to authenticated;
grant select on public.dm_message_requests to service_role;

notify pgrst, 'reload schema';
