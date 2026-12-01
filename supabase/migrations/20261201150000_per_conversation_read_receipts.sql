-- Fix for #133: Read receipts per-conversation opt-out
-- Add per-conversation read receipts preference with global default fallback

-- 1. Add read_receipts_enabled column to conversation_participants
-- This allows per-conversation override of the global profile setting
alter table public.conversation_participants
  add column if not exists read_receipts_enabled boolean;

-- 2. Add index for efficient querying
create index if not exists idx_conversation_participants_read_receipts
  on public.conversation_participants (conversation_id, user_id) where read_receipts_enabled is not null;

-- 3. Function to get effective read receipts setting for a conversation
-- Returns: conversation setting if set, otherwise global profile setting
create or replace function public.get_effective_read_receipts(p_conversation_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    cp.read_receipts_enabled,
    p.read_receipts_enabled,
    true
  ) as read_receipts_enabled
  from public.conversation_participants cp
  join public.profiles p on p.id = cp.user_id
  where cp.conversation_id = p_conversation_id
    and cp.user_id = auth.uid();
$$;

grant execute on function public.get_effective_read_receipts(uuid) to authenticated;

-- 4. Function to set per-conversation read receipts preference
create or replace function public.set_conversation_read_receipts(
  p_conversation_id uuid,
  p_enabled boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  -- Verify participation
  if not exists (
    select 1 from public.conversation_participants
    where conversation_id = p_conversation_id and user_id = auth.uid()
  ) then
    raise exception using errcode = '42501', message = 'Not a participant';
  end if;

  update public.conversation_participants
    set read_receipts_enabled = p_enabled
  where conversation_id = p_conversation_id
    and user_id = auth.uid();

  if not found then
    raise exception using errcode = '42501', message = 'Participation not found';
  end if;
end;
$$;

grant execute on function public.set_conversation_read_receipts(uuid, boolean) to authenticated;

-- 5. Function to reset to global default (clear per-conversation override)
create or replace function public.reset_conversation_read_receipts(p_conversation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Not authenticated';
  end if;

  update public.conversation_participants
    set read_receipts_enabled = null
  where conversation_id = p_conversation_id
    and user_id = auth.uid();
end;
$$;

grant execute on function public.reset_conversation_read_receipts(uuid) to authenticated;

-- 6. Update read receipts insert policy to check per-conversation setting
-- The existing policy "Users create own read receipts" needs to be updated
drop policy if exists "Users create own read receipts" on public.message_reads;

create policy "Users create own read receipts"
  on public.message_reads
  for insert
  to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.messages m
      join public.conversation_participants cp on cp.conversation_id = m.conversation_id
      where m.id = message_reads.message_id
        and cp.user_id = auth.uid()
        and m.sender_id <> auth.uid()
        -- Check effective read receipts setting
        and (
          cp.read_receipts_enabled is not null
          and cp.read_receipts_enabled = true
          or cp.read_receipts_enabled is null
          and exists (
            select 1 from public.profiles p
            where p.id = auth.uid() and p.read_receipts_enabled = true
          )
        )
    )
  );