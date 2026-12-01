-- Remove the end-to-end encryption requirement from chat. New messages are
-- stored as server-readable plaintext. Historical signal_v1 rows stay valid
-- and are shown as placeholders; the Signal key tables remain in place but are
-- no longer used by the client.

drop trigger if exists bro_require_signal_message on public.messages;
drop function if exists public.bro_require_signal_message();

drop trigger if exists bro_require_signal_scheduled_message on public.scheduled_messages;
drop function if exists public.bro_require_signal_scheduled_message();

-- Plaintext edits are allowed again. bro_guard_message_format still prevents a
-- recipient from relabelling the sender's row.
drop trigger if exists bro_block_plaintext_message_edits on public.messages;
drop function if exists public.bro_block_plaintext_message_edits();

-- Scheduled delivery now accepts plaintext jobs written by the client.
create or replace function public.dispatch_scheduled_messages()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  job public.scheduled_messages;
  next_attempts integer;
  sent integer := 0;
begin
  for job in
    select * from public.scheduled_messages
     where next_attempt_at <= now()
     order by scheduled_at
     for update skip locked
  loop
    begin
      if char_length(job.content) > 100000 then
        raise exception 'scheduled message is too large';
      end if;
      if not exists (
        select 1 from public.conversation_participants cp
         where cp.conversation_id = job.conversation_id
           and cp.user_id = job.sender_id
      ) then
        raise exception 'sender is no longer a participant';
      end if;
      if exists (
        select 1 from public.conversation_participants cp
        join public.blocked_users b
          on (b.blocker_id = job.sender_id and b.blocked_id = cp.user_id)
          or (b.blocked_id = job.sender_id and b.blocker_id = cp.user_id)
        where cp.conversation_id = job.conversation_id
          and cp.user_id <> job.sender_id
      ) then
        raise exception 'recipient blocked the sender';
      end if;
      if job.reply_to_id is not null and not exists (
        select 1 from public.messages m
         where m.id = job.reply_to_id
           and m.conversation_id = job.conversation_id
      ) then
        raise exception 'reply target is no longer valid';
      end if;

      perform set_config('bro.scheduled_dispatch', 'on', true);
      insert into public.messages
        (id, conversation_id, sender_id, content, content_format, created_at, reply_to_id)
      values
        (gen_random_uuid(), job.conversation_id, job.sender_id, job.content,
         'legacy_plaintext', now(), job.reply_to_id);
      perform set_config('bro.scheduled_dispatch', '', true);

      delete from public.scheduled_messages where id = job.id;
      sent := sent + 1;
    exception when others then
      perform set_config('bro.scheduled_dispatch', '', true);
      next_attempts := coalesce(job.attempts, 0) + 1;
      update public.scheduled_messages
         set attempts = next_attempts,
             last_error = left(sqlerrm, 300),
             next_attempt_at = now() + (least(next_attempts, 5) * interval '5 minutes')
       where id = job.id;
      if next_attempts >= 5 then
        delete from public.scheduled_messages where id = job.id;
      end if;
    end;
  end loop;
  return sent;
end;
$$;
revoke all on function public.dispatch_scheduled_messages() from public, anon, authenticated;
grant execute on function public.dispatch_scheduled_messages() to service_role;
