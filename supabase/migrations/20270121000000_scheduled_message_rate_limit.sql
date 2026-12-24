-- ============================================================
-- Scheduled-message rate limiting (closes the dispatcher bypass).
--
-- Previously, dispatch_scheduled_messages() set
-- bro.scheduled_dispatch = 'on', which made guard_message_insert() skip
-- check_message_rate(). Combined with the fact that inserting into
-- scheduled_messages had NO limit, a user could queue a large backlog that
-- would then all be delivered at once, bypassing the 30 msgs/minute limit.
--
-- Fix: enforce the same per-sender budget on scheduled sends, using a
-- separate tracking bucket (so scheduling a message does not consume the
-- immediate-message budget, and vice versa). The dispatcher checks the budget
-- before delivering each job and schedules the rest for the next window.
-- ============================================================

-- 1. Config row for the scheduled-send budget.
insert into public.rate_limit_config (limit_type, max_count, window_sec)
values ('scheduled_message_per_minute', 30, 60)
on conflict (limit_type) do nothing;

-- 2. Separate tracking table so scheduled sends do not inflate the immediate
--    message counter (and vice versa).
create table if not exists public.scheduled_message_rate_track (
  sender_id    uuid not null references public.profiles(id) on delete cascade,
  window_start timestamptz not null,
  msg_count    int not null default 0,
  primary key (sender_id, window_start)
);

create index if not exists scheduled_message_rate_track_idx
  on public.scheduled_message_rate_track (sender_id, window_start desc);

alter table public.scheduled_message_rate_track enable row level security;

-- Only the trigger / dispatcher (SECURITY DEFINER) writes this table.
create policy "SMRT writable by service role"
  on public.scheduled_message_rate_track for all to service_role
  using (true) with check (true);

create policy "SMRT readable by owners"
  on public.scheduled_message_rate_track for select to authenticated
  using (sender_id = auth.uid());

-- 3. Rate-limit a scheduled send against the dedicated budget.
create or replace function public.check_scheduled_message_rate(p_sender_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max_count  int;
  v_window_sec int;
  v_window_start timestamptz;
  v_current    int;
begin
  select max_count, window_sec into v_max_count, v_window_sec
    from public.rate_limit_config
   where limit_type = 'scheduled_message_per_minute';

  if v_max_count is null then
    v_max_count := 30;
    v_window_sec := 60;
  end if;

  v_window_start := date_trunc('minute', now()) -
                     (extract(epoch from now())::int % v_window_sec) * interval '1 second';

  insert into public.scheduled_message_rate_track (sender_id, window_start, msg_count)
  values (p_sender_id, v_window_start, 1)
  on conflict (sender_id, window_start)
  do update set msg_count = public.scheduled_message_rate_track.msg_count + 1
    returning msg_count into v_current;

  if v_current > v_max_count then
    raise exception 'scheduled send rate limit exceeded'
      using errcode = '23505';
  end if;
end;
$$;

revoke all on function public.check_scheduled_message_rate(uuid)
  from public, anon, authenticated;
grant execute on function public.check_scheduled_message_rate(uuid) to service_role;

-- 4. Client-side scheduling: enforce the budget on insert (when not the
--    dispatcher path). The dispatcher bypasses this via the internal flag and
--    enforces it itself per job, so nothing is silently lost.
create or replace function public.guard_scheduled_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  internal boolean := coalesce(current_setting('bro.scheduled_dispatch', true), '') = 'on';
begin
  if internal then
    return new; -- dispatcher enforces its own per-job budget below
  end if;
  if new.sender_id is distinct from auth.uid() then
    raise exception 'sender must be the current user';
  end if;
  perform public.check_scheduled_message_rate(new.sender_id);
  return new;
end;
$$;

drop trigger if exists guard_scheduled_insert on public.scheduled_messages;
create trigger guard_scheduled_insert
  before insert on public.scheduled_messages
  for each row execute function public.guard_scheduled_insert();

-- 5. Dispatcher: enforce the budget per job and defer the rest to the next
--    minute instead of bypassing the limit wholesale.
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
        -- Conversation vanished; drop the job rather than retry forever.
        delete from public.scheduled_messages where id = job.id;
        continue;
      end if;

      -- Enforce the per-sender scheduled-send budget BEFORE letting the
      -- dispatcher insert. If the budget is exhausted, defer the job to the
      -- next minute instead of dropping it or bypassing the limit.
      begin
        perform public.check_scheduled_message_rate(job.sender_id);
      exception when others then
        next_attempts := (
          (extract(epoch from now())::int / 60 + 1) * 60
        );
        update public.scheduled_messages
           set next_attempt_at = to_timestamp(next_attempts::double precision)
         where id = job.id;
        continue;
      end;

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
      -- Transient failure: retry the same job later rather than dropping it.
      next_attempts := now() + interval '1 minute';
      update public.scheduled_messages
         set next_attempt_at = next_attempts
       where id = job.id;
    end;
  end loop;
  return sent;
end;
$$;

revoke all on function public.dispatch_scheduled_messages() from public, anon, authenticated;
grant execute on function public.dispatch_scheduled_messages() to service_role;
