-- Status reactions and author-supplied image descriptions.
alter table public.statuses
  add column if not exists image_description text;

create table if not exists public.status_reactions (
  id uuid primary key default gen_random_uuid(),
  status_id uuid not null references public.statuses(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check (emoji in ('👍', '❤️', '😂', '😮', '😢', '🙏')),
  created_at timestamptz not null default now(),
  unique (status_id, user_id)
);

create index if not exists status_reactions_status_id_idx
  on public.status_reactions (status_id);
create index if not exists status_reactions_user_id_idx
  on public.status_reactions (user_id);

alter table public.status_reactions enable row level security;

drop policy if exists "Users read reactions on visible statuses" on public.status_reactions;
create policy "Users read reactions on visible statuses"
  on public.status_reactions for select to authenticated
  using (
    exists (
      select 1 from public.statuses s
      where s.id = status_id
        and s.expires_at > now()
        and (
          s.user_id = auth.uid()
          or s.privacy = 'everyone'
          or (
            s.privacy = 'contacts'
            and exists (
              select 1 from public.conversation_participants a
              join public.conversation_participants b using (conversation_id)
              where a.user_id = auth.uid() and b.user_id = s.user_id
            )
          )
          or (
            s.privacy = 'followers'
            and exists (
              select 1 from public.user_follows f
              where f.follower_id = auth.uid() and f.followed_id = s.user_id
            )
          )
          or (
            s.privacy = 'close_friends'
            and exists (
              select 1 from public.close_friend_members c
              where c.owner_id = s.user_id and c.friend_id = auth.uid()
            )
          )
        )
    )
  );

drop policy if exists "Users manage own reactions" on public.status_reactions;
create policy "Users manage own reactions"
  on public.status_reactions for all to authenticated
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.statuses s
      where s.id = status_id and s.expires_at > now()
    )
  );

alter publication supabase_realtime add table public.status_reactions;
