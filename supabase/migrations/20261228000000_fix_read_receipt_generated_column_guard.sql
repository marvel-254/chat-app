-- Generated columns are not populated yet in PostgreSQL BEFORE UPDATE triggers.
-- Ignore content_tsv in the unchanged-row check; it is derived from content,
-- which recipients still cannot modify.
create or replace function public.guard_message_update()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  my_uid uuid := auth.uid();
  is_participant boolean;
begin
  if my_uid is null then
    raise exception 'unauthenticated call';
  end if;

  is_participant := exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = old.conversation_id
      and cp.user_id = my_uid
  );

  if not is_participant then
    raise exception 'only conversation participants may update this message';
  end if;

  if new.conversation_id is distinct from old.conversation_id
     or new.sender_id is distinct from old.sender_id
     or new.created_at is distinct from old.created_at
     or new.id is distinct from old.id then
    raise exception 'message identity fields cannot be changed';
  end if;

  if my_uid = old.sender_id then
    if new.content is distinct from old.content then
      if old.created_at < now() - interval '15 minutes' then
        raise exception 'message edit window has expired';
      end if;
      new.original_content := coalesce(old.original_content, old.content);
      new.edited_at := now();
    end if;
  else
    if new.read_at is not distinct from old.read_at or new.read_at is null then
      raise exception 'recipients may only set read_at';
    end if;
    if (to_jsonb(new) - 'read_at' - 'content_tsv')
       is distinct from (to_jsonb(old) - 'read_at' - 'content_tsv') then
      raise exception 'recipients may only set read_at';
    end if;
  end if;

  return new;
end;
$$;
