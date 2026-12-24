-- ============================================================
-- Include the sender in claimed push deliveries.
--
-- claim_bro_push() returned the delivery row but not the originating sender,
-- so the push worker could not evaluate bro_delivery_hints()'s p_sender_id
-- (it passed null, which made hint evaluation fail open and silently skip
-- mute/mention handling). bro_eligible_push exposes a.sender_id, so surface it
-- by appending sender_id to the return table (appending keeps the existing
-- column order for any positional consumers).
-- ============================================================

-- create or replace cannot change the OUT-table shape; drop and recreate.
drop function if exists public.claim_bro_push();

create or replace function public.claim_bro_push() returns table (
  id text, attempts int, token text, platform text, device_id uuid,
  recipient_id uuid, conversation_id uuid, source_id uuid, kind text,
  expires_at timestamptz, sender_id uuid
) language plpgsql security definer set search_path = '' as $$
begin
    insert into public.bro_push_deliveries(kind,source_id,event_day,device_id)
      select a.kind,a.source_id,a.event_day,a.device_id from public.bro_eligible_push a
      where not exists (select 1 from public.bro_push_deliveries existing
        where (existing.kind,existing.source_id,existing.event_day,existing.device_id)
            = (a.kind,a.source_id,a.event_day,a.device_id))
      order by (a.kind = 'incoming_call') desc, a.expires_at limit 500
      on conflict on constraint bro_push_deliveries_kind_source_id_event_day_device_id_key do nothing;
  return query
  with due as (
    select q.id, a.token, a.platform, a.user_id, a.conversation_id, a.expires_at, a.sender_id
    from public.bro_push_deliveries q join public.bro_eligible_push a on (q.kind,q.source_id,q.event_day,q.device_id) = (a.kind,a.source_id,a.event_day,a.device_id)
    where q.status = 'pending' and q.attempts < 5 and q.available_at <= now()
    order by (q.kind = 'incoming_call') desc, q.available_at, q.id limit 32 for update of q skip locked
  )
  update public.bro_push_deliveries q set attempts = q.attempts + 1, available_at = now() + interval '2 minutes'
    from due where q.id = due.id returning q.id::text,q.attempts,due.token,due.platform,q.device_id,
    due.user_id,due.conversation_id,q.source_id,q.kind,due.expires_at,due.sender_id;
end $$;

revoke all on function public.claim_bro_push() from public, anon, authenticated;
grant execute on function public.claim_bro_push() to service_role;
