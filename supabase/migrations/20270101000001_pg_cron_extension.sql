-- Add pg_cron extension for automated message cleanup
create extension if not exists pg_cron;

-- Schedule daily cleanup of expired messages at 3 AM
select cron.schedule(
  'delete_expired_messages_scheduled',
  '0 3 * * *',  -- Run daily at 3 AM
  $$
  DELETE FROM public.messages WHERE expires_at < now();
  $$
);

-- Also schedule cleanup of expired statuses
select cron.schedule(
  'delete_expired_statuses_scheduled',
  '0 4 * * *',  -- Run daily at 4 AM
  $$
  DELETE FROM public.statuses WHERE expires_at < now();
  $$
);