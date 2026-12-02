-- Fix: scheduled message dispatch was bypassing rate limit via
-- bro.scheduled_dispatch='on'. The dispatcher now calls check_message_rate
-- directly so the service_role cron job still enforces the per-sender
-- per-minute limit without exposing the RPC to regular clients.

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
      if btrim(job.content) = '' or char_length(job.content) > 4000 then
        raise exception 'invalid scheduled content';
      end if;
      if not exists (
        select 1 from public.conversation_participants cp
         where cp.conversation_id = job.conversation_id
           and cp.user_id = job.sender_id
      ) then
        raise exception 'sender is no longer a participant';
      end if;
      if exists (
        select 1
          from public.conversation_participants cp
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

      -- Enforce the same per-sender, per-minute rate limit that
      -- guard_message_insert applies to client messages. The function
      -- is SECURITY DEFINER and callable by service_role, so it can
      -- be invoked here without the bro.scheduled_dispatch bypass.
      perform public.check_message_rate(job.sender_id);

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
