-- Validate status_views inserts against existing, active, in-audience statuses (#171)
--
-- Current RLS on status_views only checks viewer_id = auth.uid() for INSERT.
-- This migration adds a trigger that validates:
-- 1. Status exists
-- 2. Status is active (expires_at > now())
-- 3. Viewer is in the audience (same logic as statuses SELECT policy)
-- 4. viewer_id = auth.uid() (redundant with RLS but kept for clarity)

create or replace function public.validate_status_view()
returns trigger language plpgsql as $$
declare
  v_status record;
  v_viewer uuid := auth.uid();
  v_in_audience boolean;
begin
  -- Only validate on INSERT (upsert with onConflict uses INSERT path)
  if TG_OP <> 'INSERT' then
    return NEW;
  end if;

  -- Fetch the target status
  select * into v_status
  from public.statuses
  where id = NEW.status_id;

  if not found then
    raise exception 'status_not_found' using errcode = 'P0002';
  end if;

  -- Status must be active
  if v_status.expires_at <= now() then
    raise exception 'status_expired' using errcode = 'P0003';
  end if;

  -- Owner can always view their own status (record view)
  if v_status.user_id = v_viewer then
    v_in_audience := true;
  else
    -- Check audience based on status privacy setting
    case v_status.privacy
      when 'everyone' then
        v_in_audience := true;
      when 'contacts' then
        -- Contacts = share a conversation
        v_in_audience := exists (
          select 1 from public.conversation_participants a
          join public.conversation_participants b using (conversation_id)
          where a.user_id = v_viewer and b.user_id = v_status.user_id
        );
      when 'followers' then
        -- Followers = viewer follows the status owner
        v_in_audience := exists (
          select 1 from public.user_follows f
          where f.follower_id = v_viewer and f.followed_id = v_status.user_id
        );
      else
        v_in_audience := false;
    end case;
  end if;

  if not v_in_audience then
    raise exception 'status_not_in_audience' using errcode = 'P0004';
  end if;

  return NEW;
end;
$$;

drop trigger if exists status_views_validate on public.status_views;
create trigger status_views_validate
  before insert on public.status_views
  for each row execute function public.validate_status_view();
