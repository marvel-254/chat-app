-- ============================================================
-- Schedule automatic cleanup of expired messages
-- Runs delete_expired_messages() every minute via pg_cron
-- ============================================================

-- Enable pg_cron extension (if not already enabled)
create extension if not exists pg_cron;

-- Schedule the cleanup job to run every minute
-- This physically removes messages where expires_at <= now()
select cron.schedule(
  'cleanup-expired-messages',
  '* * * * *',  -- every minute
  $$
  select public.delete_expired_messages();
  $$
);

-- Also schedule a daily vacuum to reclaim space
select cron.schedule(
  'vacuum-messages-table',
  '0 3 * * *',  -- 3 AM daily
  $$
  vacuum (analyze) public.messages;
  $$
);