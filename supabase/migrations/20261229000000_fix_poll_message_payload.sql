-- Messages carry a complete poll card snapshot because the chat stream reads
-- messages directly. The poll and option rows remain the source of truth.
create or replace function public.create_poll(
  p_conversation_id uuid,
  p_question text,
  p_options text[],
  p_allows_multiple boolean default false,
  p_expires_at timestamptz default null,
  p_reply_to_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_message_id uuid := gen_random_uuid();
  v_poll_id uuid := gen_random_uuid();
  v_user_id uuid := auth.uid();
  v_option text;
  v_option_id uuid;
  v_position int := 0;
  v_options jsonb := '[]'::jsonb;
  v_item jsonb;
begin
  if v_user_id is null or not exists (
    select 1 from public.conversation_participants
    where conversation_id = p_conversation_id and user_id = v_user_id
  ) then
    raise exception 'User is not a participant of this conversation';
  end if;
  if p_question is null or length(btrim(p_question)) = 0
     or length(p_question) > 160 then
    raise exception 'Poll questions must be between 1 and 160 characters';
  end if;
  if p_options is null or array_length(p_options, 1) < 2 then
    raise exception 'Poll must have at least 2 options';
  end if;
  if array_length(p_options, 1) > 10 then
    raise exception 'Poll cannot have more than 10 options';
  end if;

  foreach v_option in array p_options loop
    if v_option is null or length(btrim(v_option)) = 0 or length(btrim(v_option)) > 80 then
      raise exception 'Poll options must be between 1 and 80 characters';
    end if;
    v_position := v_position + 1;
    v_option_id := gen_random_uuid();
    v_options := v_options || jsonb_build_array(jsonb_build_object(
      'id', v_option_id,
      'text', btrim(v_option),
      'position', v_position,
      'vote_count', 0,
      'voted_by_me', false
    ));
  end loop;

  insert into public.messages (
    id, conversation_id, sender_id, content, content_format, reply_to_id
  ) values (
    v_message_id,
    p_conversation_id,
    v_user_id,
    jsonb_build_object(
      'id', v_poll_id,
      'message_id', v_message_id,
      'conversation_id', p_conversation_id,
      'creator_id', v_user_id,
      'question', btrim(p_question),
      'allows_multiple', coalesce(p_allows_multiple, false),
      'expires_at', p_expires_at,
      'created_at', now(),
      'options', v_options,
      'total_votes', 0
    )::text,
    'poll_v1',
    p_reply_to_id
  );

  insert into public.polls (
    id, message_id, conversation_id, creator_id, question, allows_multiple, expires_at
  ) values (
    v_poll_id, v_message_id, p_conversation_id, v_user_id,
    btrim(p_question), coalesce(p_allows_multiple, false), p_expires_at
  );

  for v_item in select value from jsonb_array_elements(v_options) loop
    insert into public.poll_options (id, poll_id, text, position)
    values (
      (v_item->>'id')::uuid,
      v_poll_id,
      v_item->>'text',
      (v_item->>'position')::int
    );
  end loop;

  return v_message_id;
end;
$$;

-- Repair poll cards already in message history so Poll.fromJson can render
-- them and vote RPCs receive a real poll id.
update public.messages m
set content = jsonb_build_object(
  'id', p.id,
  'message_id', m.id,
  'conversation_id', p.conversation_id,
  'creator_id', p.creator_id,
  'question', p.question,
  'allows_multiple', p.allows_multiple,
  'expires_at', p.expires_at,
  'created_at', p.created_at,
  'options', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', po.id,
      'text', po.text,
      'position', po.position,
      'vote_count', 0,
      'voted_by_me', false
    ) order by po.position)
    from public.poll_options po
    where po.poll_id = p.id
  ), '[]'::jsonb),
  'total_votes', 0
)::text
from public.polls p
where p.message_id = m.id
  and m.content_format = 'poll_v1';

-- Keep the voting/results RPC in the same complete shape as the message
-- snapshot. Poll.fromJson requires the ownership and conversation fields.
create or replace function public.get_poll_results(p_poll_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_poll record;
  v_options jsonb;
  v_user_votes uuid[];
begin
  select p.*
  into v_poll
  from public.polls p
  join public.conversation_participants cp
    on cp.conversation_id = p.conversation_id
  where p.id = p_poll_id and cp.user_id = v_user_id
  limit 1;

  if not found then
    raise exception 'Poll not found or user not a participant';
  end if;

  select array_agg(option_id)
  into v_user_votes
  from public.poll_votes
  where poll_id = p_poll_id and user_id = v_user_id;

  select jsonb_agg(jsonb_build_object(
    'id', po.id,
    'text', po.text,
    'position', po.position,
    'vote_count', coalesce(vote_counts.cnt, 0),
    'voted_by_me', po.id = any(v_user_votes)
  ) order by po.position)
  into v_options
  from public.poll_options po
  left join lateral (
    select count(*) as cnt
    from public.poll_votes pv
    where pv.option_id = po.id
  ) vote_counts on true
  where po.poll_id = p_poll_id;

  return jsonb_build_object(
    'id', v_poll.id,
    'message_id', v_poll.message_id,
    'conversation_id', v_poll.conversation_id,
    'creator_id', v_poll.creator_id,
    'question', v_poll.question,
    'allows_multiple', v_poll.allows_multiple,
    'expires_at', v_poll.expires_at,
    'options', coalesce(v_options, '[]'::jsonb),
    'total_votes', (
      select count(*) from public.poll_votes where poll_id = p_poll_id
    ),
    'created_at', v_poll.created_at
  );
end;
$$;
