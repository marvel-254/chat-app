-- Fix SECURITY DEFINER views: add security_barrier and document intentional design
-- Issue #256: [Security] Audit Supabase SECURITY DEFINER views against user privacy rules
-- The views visible_profiles and converse_rows are SECURITY DEFINER by design:
-- they run with owner privileges to bypass RLS on underlying tables while
-- implementing privacy masking logic in the view definition itself (CASE statements).
-- This is a deliberate pattern to enforce privacy at the database level.
-- Adding security_barrier = true ensures query optimizer respects RLS boundaries.

-- Fix converse_rows: ensure security_barrier and explicit security_invoker
-- (view already has both; this block re-asserts grants only)
create or replace view public.converse_rows
with (security_barrier = true, security_invoker = false) as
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

-- Grant SELECT on the view to authenticated users only
revoke all on public.converse_rows from public, anon;
grant select on public.converse_rows to authenticated;


-- Grants on visible_profiles: readable by authenticated and anon (for public profile lookups)
revoke all on public.visible_profiles from public;
grant select on public.visible_profiles to anon, authenticated;
grant select on public.converse_rows to authenticated;

-- Comment on views documenting the intentional SECURITY DEFINER design
comment on view public.visible_profiles is
'SECURITY DEFINER view (security_invoker=false) with security_barrier=true.
Intentionally runs as view owner to bypass RLS on profiles table while applying
privacy masking (photo/About/last_seen visibility) via CASE logic. This is the
enforced privacy boundary for all client profile reads.';

comment on view public.converse_rows is
'SECURITY DEFINER view (security_invoker=false) with security_barrier=true.
Intentionally runs as view owner to read conversation metadata and join with
profiles for peer avatar while respecting photo_visibility. All conversation
list RPCs read from this view, inheriting the privacy logic automatically.';
