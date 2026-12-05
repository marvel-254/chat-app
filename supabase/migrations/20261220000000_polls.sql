-- ============================================================
-- Polls in Conversations
-- ============================================================

-- -----------------------------------------------------------------
-- polls: one poll per message (the message holds poll metadata)
-- -----------------------------------------------------------------
create table if not exists public.polls (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null unique references public.messages(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  creator_id uuid not null references auth.users(id) on delete cascade,
  question text not null,
  allows_multiple boolean not null default false,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists polls_conversation_id_idx
  on public.polls (conversation_id, created_at desc);

-- RLS: participants can view polls
alter table public.polls enable row level security;

create policy "Participants can view polls"
  on public.polls
  for select
  to authenticated
  using (
    exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = polls.conversation_id
        and cp.user_id = auth.uid()
    )
  );

-- RLS: conversation participants can create polls (insert message + poll together via RPC)
create policy "Participants can create polls"
  on public.polls
  for insert
  to authenticated
  with check (
    exists (
      select 1 from public.conversation_participants cp
      where cp.conversation_id = polls.conversation_id
        and cp.user_id = auth.uid()
    )
    and creator_id = auth.uid()
  );

-- -----------------------------------------------------------------
-- poll_options: options for each poll
-- -----------------------------------------------------------------
create table if not exists public.poll_options (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.polls(id) on delete cascade,
  text text not null,
  position int not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists poll_options_poll_id_idx
  on public.poll_options (poll_id, position);

-- RLS: same as polls (viewable by participants)
alter table public.poll_options enable row level security;

create policy "Participants can view poll options"
  on public.poll_options
  for select
  to authenticated
  using (
    exists (
      select 1 from public.polls p
      join public.conversation_participants cp on cp.conversation_id = p.conversation_id
      where p.id = poll_options.poll_id
        and cp.user_id = auth.uid()
    )
  );

-- -----------------------------------------------------------------
-- poll_votes: one vote per user per option (or multiple if allows_multiple)
-- -----------------------------------------------------------------
create table if not exists public.poll_votes (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.polls(id) on delete cascade,
  option_id uuid not null references public.poll_options(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (poll_id, option_id, user_id)
);

create index if not exists poll_votes_poll_id_idx
  on public.poll_votes (poll_id);

-- RLS: participants can view votes
alter table public.poll_votes enable row level security;

create policy "Participants can view poll votes"
  on public.poll_votes
  for select
  to authenticated
  using (
    exists (
      select 1 from public.polls p
      join public.conversation_participants cp on cp.conversation_id = p.conversation_id
      where p.id = poll_votes.poll_id
        and cp.user_id = auth.uid()
    )
  );

-- RLS: authenticated users can vote (insert own vote)
create policy "Users can vote"
  on public.poll_votes
  for insert
  to authenticated
  with check (user_id = auth.uid());

-- RLS: users can remove their own vote
create policy "Users can remove own vote"
  on public.poll_votes
  for delete
  to authenticated
  using (user_id = auth.uid());


-- -----------------------------------------------------------------
-- RPC: create_poll - creates message + poll + options atomically
-- -----------------------------------------------------------------
create or replace function public.create_poll(
  p_conversation_id uuid,
  p_question text,
  p_options text[],
  p_allows_multiple boolean default false,
  p_expires_at timestamptz default null,
  p_reply_to_id uuid default null
) returns uuid language plpgsql security definer as $$
declare
  v_message_id uuid;
  v_poll_id uuid;
  v_user_id uuid := auth.uid();
  v_option text;
  v_position int := 0;
begin
  -- Verify user is a participant
  if not exists (
    select 1 from public.conversation_participants
    where conversation_id = p_conversation_id and user_id = v_user_id
  ) then
    raise exception 'User is not a participant of this conversation';
  end if;

  -- Validate options
  if p_options is null or array_length(p_options, 1) < 2 then
    raise exception 'Poll must have at least 2 options';
  end if;
  if array_length(p_options, 1) > 10 then
    raise exception 'Poll cannot have more than 10 options';
  end if;

  -- Create the message (content is JSON with poll metadata for display)
  insert into public.messages (conversation_id, sender_id, content, content_format, reply_to_id)
  values (
    p_conversation_id,
    v_user_id,
    jsonb_build_object(
      'type', 'poll',
      'question', p_question,
      'allows_multiple', p_allows_multiple,
      'expires_at', p_expires_at
    )::text,
    'poll_v1',
    p_reply_to_id
  ) returning id into v_message_id;

  -- Create the poll
  insert into public.polls (message_id, conversation_id, creator_id, question, allows_multiple, expires_at)
  values (v_message_id, p_conversation_id, v_user_id, p_question, p_allows_multiple, p_expires_at)
  returning id into v_poll_id;

  -- Create options
  foreach v_option in array p_options loop
    v_position := v_position + 1;
    insert into public.poll_options (poll_id, text, position)
    values (v_poll_id, v_option, v_position);
  end loop;

  return v_message_id;
end;
$$;


-- -----------------------------------------------------------------
-- RPC: vote_poll - cast or change a vote
-- -----------------------------------------------------------------
create or replace function public.vote_poll(
  p_poll_id uuid,
  p_option_id uuid,
  p_add boolean default true
) returns void language plpgsql security definer as $$
declare
  v_user_id uuid := auth.uid();
  v_poll record;
  v_existing record;
begin
  -- Get poll with conversation check
  select p.*, cp.user_id as participant_check
  into v_poll
  from public.polls p
  join public.conversation_participants cp on cp.conversation_id = p.conversation_id
  where p.id = p_poll_id
    and cp.user_id = v_user_id
  limit 1;

  if not found then
    raise exception 'Poll not found or user not a participant';
  end if;

  -- Verify option belongs to this poll
  if not exists (
    select 1 from public.poll_options
    where id = p_option_id and poll_id = p_poll_id
  ) then
    raise exception 'Invalid option for this poll';
  end if;

  -- Check if poll expired
  if v_poll.expires_at is not null and v_poll.expires_at < now() then
    raise exception 'Poll has expired';
  end if;

  if p_add then
    -- Check multiple choice constraint
    if not v_poll.allows_multiple then
      -- Remove any existing vote on other options for this poll
      delete from public.poll_votes
      where poll_id = p_poll_id and user_id = v_user_id and option_id != p_option_id;
    end if;

    -- Insert or update vote
    insert into public.poll_votes (poll_id, option_id, user_id)
    values (p_poll_id, p_option_id, v_user_id)
    on conflict (poll_id, option_id, user_id) do nothing;
  else
    -- Remove vote
    delete from public.poll_votes
    where poll_id = p_poll_id and option_id = p_option_id and user_id = v_user_id;
  end if;
end;
$$;


-- -----------------------------------------------------------------
-- RPC: get_poll_results - returns poll with options and vote counts
-- -----------------------------------------------------------------
create or replace function public.get_poll_results(
  p_poll_id uuid
) returns jsonb language plpgsql security definer as $$
declare
  v_user_id uuid := auth.uid();
  v_poll record;
  v_options jsonb;
  v_user_votes uuid[];
begin
  -- Get poll with participant check
  select p.*
  into v_poll
  from public.polls p
  join public.conversation_participants cp on cp.conversation_id = p.conversation_id
  where p.id = p_poll_id
    and cp.user_id = v_user_id
  limit 1;

  if not found then
    raise exception 'Poll not found or user not a participant';
  end if;

  -- Get user's current votes for this poll
  select array_agg(option_id) into v_user_votes
  from public.poll_votes
  where poll_id = p_poll_id and user_id = v_user_id;

  -- Get options with vote counts
  select jsonb_agg(jsonb_build_object(
    'id', po.id,
    'text', po.text,
    'position', po.position,
    'vote_count', coalesce(vote_counts.cnt, 0),
    'voted_by_me', po.id = any(v_user_votes)
  ) order by po.position) into v_options
  from public.poll_options po
  left join lateral (
    select count(*) as cnt from public.poll_votes pv where pv.option_id = po.id
  ) vote_counts on true
  where po.poll_id = p_poll_id;

  return jsonb_build_object(
    'id', v_poll.id,
    'message_id', v_poll.message_id,
    'question', v_poll.question,
    'allows_multiple', v_poll.allows_multiple,
    'expires_at', v_poll.expires_at,
    'options', v_options,
    'total_votes', (
      select count(*) from public.poll_votes where poll_id = p_poll_id
    ),
    'created_at', v_poll.created_at
  );
end;
$$;


-- -----------------------------------------------------------------
-- Realtime publication
-- -----------------------------------------------------------------
alter publication supabase_realtime add table public.polls;
alter publication supabase_realtime add table public.poll_options;
alter publication supabase_realtime add table public.poll_votes;
