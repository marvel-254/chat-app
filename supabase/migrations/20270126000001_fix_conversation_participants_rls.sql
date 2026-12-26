-- ============================================================
-- Fix RLS recursion in conversation_participants policies
-- Issue: 42P17 infinite recursion from self-referencing EXISTS
-- Fix: Use SECURITY DEFINER helper is_conversation_member()
-- ============================================================

-- Fix the "Users can view conversation participants" policy from 20261210073513
drop policy if exists "Users can view conversation participants" on public.conversation_participants;
create policy "Users can view conversation participants"
  on public.conversation_participants for select
  using (
    user_id = (select auth.uid())
    or public.is_conversation_member(conversation_id)
  );

-- ============================================================
