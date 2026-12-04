-- Clean up chat attachment objects on delete-for-everyone and expiry
-- Issue #153

-- 1. Add helper function to extract attachment path from message content
-- and delete the corresponding storage object (if using Cloudflare R2 worker)
create or replace function public.delete_attachment_if_exists(message_content text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_worker_url text := nullif(current_setting('app.storage_worker_url', true), '');
  v_attachment jsonb;
  v_object_path text;
begin
  -- Without a configured worker there is no R2 object to clean up.
  if v_worker_url is null then return; end if;
  if message_content not like 'attachment:%' then return; end if;

  begin
    v_attachment := substring(message_content from '^attachment:(.+)$')::jsonb;
    v_object_path := v_attachment->>'path';
  exception when others then
    return;
  end;

  -- Only well-formed chat object keys may be deleted. The worker still
  -- enforces uploader authorization.
  if v_object_path is null
     or v_object_path !~ '^[A-Za-z0-9_-]+/[A-Za-z0-9_-]+/[A-Za-z0-9._-]+$' then
    return;
  end if;

  -- Best-effort cleanup: never block message deletion/expiry on HTTP failure.
  begin
    perform net.http_post(
      v_worker_url || '/delete',
      jsonb_build_object('key', v_object_path),
      jsonb_build_object('apikey', current_setting('app.supabase_anon_key', true)),
      5000
    );
  exception when others then
    raise notice 'attachment cleanup skipped for %: %', v_object_path, sqlerrm;
  end;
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
