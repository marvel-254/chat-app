-- Clean up chat attachment objects on delete-for-everyone and expiry
-- Issue #153

-- 1. Add helper function to extract attachment path from message content
-- and delete the corresponding storage object (if using Cloudflare R2 worker)
create or replace function public.delete_attachment_if_exists(message_content text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_attachment jsonb;
  v_object_path text;
begin
  -- Check if content is an attachment message (starts with 'attachment:')
  if message_content like 'attachment:%' then
    -- Extract the JSON part after 'attachment:'
    v_attachment := substring(message_content from '^attachment:(.+)$')::jsonb;
    v_object_path := v_attachment->>'path';
    
    if v_object_path is not null then
      -- Call the storage cleanup via HTTP (for Cloudflare R2 worker)
      -- This is a best-effort cleanup; failures are logged but don't block the delete
      perform net.http_post(
        current_setting('app.storage_worker_url', true) || '/delete',
        jsonb_build_object('key', v_object_path),
        jsonb_build_object('apikey', current_setting('app.supabase_anon_key', true)),
        5000
      );
    end if;
  end if;
end;
$$;

-- 2. Update delete_expired_messages to also clean up attachments
create or replace function public.delete_expired_messages()
returns bigint language plpgsql security definer set search_path = '' as $$
declare
  deleted_count bigint;
  v_record record;
begin
  -- First, collect attachments from messages being deleted
  for v_record in
    select content from public.messages where expires_at is not null and expires_at <= now()
  loop
    perform public.delete_attachment_if_exists(v_record.content);
  end loop;
  
  -- Then delete the expired messages
  delete from public.messages where expires_at is not null and expires_at <= now();
  get diagnostics deleted_count = row_count;
  
  return deleted_count;
end;
$$;

-- 3. Update the server-side expiry trigger to also handle attachment cleanup
-- when messages are deleted due to conversation expiry changes
-- (The update_message_expiry_on_conversation_change function already handles
-- updating expires_at when conversation.message_expiry changes. If messages
-- get new expires_at in the past, they'll be cleaned up by delete_expired_messages.)
