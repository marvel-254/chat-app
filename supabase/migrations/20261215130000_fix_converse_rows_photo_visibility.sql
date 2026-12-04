-- Fix: Make conversation-list RPC respect photo visibility
-- Issue #151: When peer's photo_visibility = 'nobody', peer_avatar_url should be null
-- (or only shown to self). Previously the view unconditionally exposed p.avatar_url.

create or replace view public.converse_rows as
select
  c.id as conversation_id,
  c.created_at,
  c.updated_at,
  (select p.id from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_id,
  (select p.username from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_username,
  (select p.display_name from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_display_name,
  -- Respect photo_visibility: only show avatar when visible to viewer
  (select
     case
       when p.photo_visibility = 'everyone' then p.avatar_url
       when p.photo_visibility = 'contacts'
         and public.shares_conversation(auth.uid(), p.id) then p.avatar_url
       else null
     end
   from public.profiles p
     join public.conversation_participants cp on cp.user_id = p.id
    where cp.conversation_id = c.id and cp.user_id <> auth.uid()
    limit 1) as peer_avatar_url,
  (select m.content from public.messages m
    where m.conversation_id = c.id
    order by m.created_at desc limit 1) as last_message,
  (select m.created_at from public.messages m
    where m.conversation_id = c.id
    order by m.created_at desc limit 1) as last_message_at,
  (select count(*) from public.messages m
    where m.conversation_id = c.id
      and m.sender_id <> auth.uid()
      and m.read_at is null
  ) as unread_count,
  (exists (
    select 1 from public.conversation_locks cl
    where cl.conversation_id = c.id and cl.user_id = auth.uid()
  )) as is_locked,
  (select m.content_format from public.messages m
    where m.conversation_id = c.id
    order by m.created_at desc limit 1) as last_message_format
from public.conversations c
where exists (
  select 1 from public.conversation_participants cp
  where cp.conversation_id = c.id and cp.user_id = auth.uid()
);

-- The RPCs (get_conversations_for_user, get_all_conversations_for_user) read
-- from this view, so they inherit the fix automatically. No need to recreate them.
