-- ============================================================
-- Smart search across every conversation the caller belongs to
-- ============================================================

-- Trigram similarity gives typo-tolerant matches in addition to the
-- existing full-text index on messages.content_tsv.
create extension if not exists pg_trgm;

create index if not exists messages_content_trgm_idx
  on public.messages using gin (content gin_trgm_ops);

create or replace function public.search_all_messages(
  p_query text,
  p_limit int default 30,
  p_offset int default 0
) returns table (
  id uuid,
  conversation_id uuid,
  sender_id uuid,
  content text,
  created_at timestamptz,
  snippet text
) language plpgsql security definer as $$
declare
  v_user_id uuid := auth.uid();
  v_query text := btrim(coalesce(p_query, ''));
begin
  if v_user_id is null then
    raise exception 'Not authenticated';
  end if;

  if v_query = '' then
    raise exception 'Search query cannot be empty';
  end if;

  if p_limit < 1 or p_limit > 100 then
    p_limit := 30;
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
    m.created_at,
    ts_headline(
      'simple',
      m.content,
      plainto_tsquery('simple', v_query),
      'StartSel=<mark>, StopSel=</mark>, MaxWords=20, MinWords=6, ShortWord=2'
    ) as snippet
  from public.messages m
  join public.conversation_participants cp
    on cp.conversation_id = m.conversation_id
   and cp.user_id = v_user_id
  where (
      m.content_tsv @@ plainto_tsquery('simple', v_query)
      or m.content % v_query
      or m.content ilike '%' || v_query || '%'
    )
    and (m.expires_at is null or m.expires_at > now())
  order by m.created_at desc
  limit p_limit offset p_offset;
end;
$$;

revoke all on function public.search_all_messages(text, int, int) from public, anon;
grant execute on function public.search_all_messages(text, int, int) to authenticated;
