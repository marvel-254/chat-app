-- ============================================================
-- In-chat message search
-- ============================================================

-- -----------------------------------------------------------------
-- Full-text search index on messages.content
-- -----------------------------------------------------------------
alter table public.messages
  add column if not exists content_tsv tsvector
  generated always as (
    to_tsvector('simple', coalesce(content, ''))
  ) stored;

create index if not exists messages_content_tsv_idx
  on public.messages using gin (content_tsv);

-- -----------------------------------------------------------------
-- RPC: search_messages - full-text search within a conversation
-- -----------------------------------------------------------------
create or replace function public.search_messages(
  p_conversation_id uuid,
  p_query text,
  p_limit int default 50,
  p_offset int default 0
) returns table (
  id uuid,
  conversation_id uuid,
  sender_id uuid,
  content text,
  content_format text,
  created_at timestamptz,
  read_at timestamptz,
  expires_at timestamptz,
  reply_to_id uuid,
  snippet text
) language plpgsql security definer as $$
declare
  v_user_id uuid := auth.uid();
begin
  -- Verify participation
  if not exists (
    select 1 from public.conversation_participants
    where conversation_id = p_conversation_id and user_id = v_user_id
  ) then
    raise exception 'User is not a participant of this conversation';
  end if;

  if p_query is null or trim(p_query) = '' then
    raise exception 'Search query cannot be empty';
  end if;

  if p_limit < 1 or p_limit > 100 then
    p_limit := 50;
  end if;

  if p_offset < 0 then
    p_offset := 0;
  end if;

  return query
  select
    m.id,
    m.conversation_id,
    m.sender_id,
    m.content,
    case when m.content_format is null then 'legacy_unversioned' else m.content_format end,
    m.created_at,
    m.read_at,
    m.expires_at,
    m.reply_to_id,
    ts_headline(
      'simple',
      m.content,
      plainto_tsquery('simple', p_query),
      'StartSel=<mark>, StopSel=</mark>, MaxWords=20, MinWords=6, ShortWord=2'
    ) as snippet
  from public.messages m
  where m.conversation_id = p_conversation_id
    and m.content_tsv @@ plainto_tsquery('simple', p_query)
    and (m.expires_at is null or m.expires_at > now())
  order by m.created_at desc
  limit p_limit offset p_offset;
end;
$$;
