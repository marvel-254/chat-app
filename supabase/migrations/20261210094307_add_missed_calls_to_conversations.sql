-- Add missed call tracking to conversations
-- Issue #234: Surface missed calls on conversation rows

-- Function to check for unseen missed calls in a conversation
create or replace function public.get_unseen_missed_call_count(p_conversation_id uuid, p_user_id uuid)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
begin
  select count(*)
  into v_count
  from public.call_history ch
  join public.conversation_participants cp on cp.conversation_id = ch.conversation_id
  where ch.conversation_id = p_conversation_id
    and cp.user_id = p_user_id
    and ch.user_id = p_user_id
    and ch.direction = 'incoming'
    and ch.status = 'missed'
    and ch.started_at > coalesce((
      select max(read_at)
      from public.messages m
      join public.conversation_participants cp2 on cp2.conversation_id = m.conversation_id
      where m.conversation_id = p_conversation_id
        and cp2.user_id = p_user_id
        and m.sender_id != p_user_id
    ), '1970-01-01'::timestamptz);

  return v_count;
end;
$$;

grant execute on function public.get_unseen_missed_call_count(uuid, uuid) to authenticated;

-- Add a view to get conversations with missed call info
create or replace view public.conversations_with_missed_calls as
select
  c.*,
  coalesce(mc.missed_count, 0) as missed_call_count
from public.get_conversations_for_user() c
left join lateral (
  select count(*) as missed_count
  from public.call_history ch
  join public.conversation_participants cp on cp.conversation_id = ch.conversation_id
  where ch.conversation_id = c.conversation_id
    and cp.user_id = auth.uid()
    and ch.user_id = auth.uid()
    and ch.direction = 'incoming'
    and ch.status = 'missed'
    and ch.started_at > coalesce((
      select max(m.read_at)
      from public.messages m
      join public.conversation_participants cp2 on cp2.conversation_id = m.conversation_id
      where m.conversation_id = c.conversation_id
        and cp2.user_id = auth.uid()
        and m.sender_id != auth.uid()
    ), '1970-01-01'::timestamptz)
) mc on true;