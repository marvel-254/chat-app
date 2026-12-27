-- Statuses: remove the obsolete lifetime trigger and unify audience checks.
--
-- 20270125000000 created set_status_expires_at() using NEW.expires_in after
-- that column had been removed. The newer enforce_status_lifetime trigger is
-- authoritative (created_at + 48 hours), so the obsolete trigger/function are
-- removed here. All status reads, views, reactions, and private media then use
-- the same active/audience predicate.

drop trigger if exists set_status_expires_at_trigger on public.statuses;
drop function if exists public.set_status_expires_at() cascade;

-- The lifetime trigger must not trust a client-supplied created_at either.
-- Authenticated inserts always use the database clock; service-role/admin
-- imports without a JWT can still restore historical timestamps. Both values
-- are derived from one server timestamp so the lifetime is exactly 48 hours.
create or replace function public.enforce_status_lifetime()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := now();
begin
  if TG_OP = 'INSERT' then
    if auth.uid() is not null then
      new.created_at := v_now;
    end if;
    new.expires_at := new.created_at + interval '48 hours';
    return new;
  end if;

  if TG_OP = 'UPDATE' then
    if new.expires_at > old.expires_at then
      raise exception 'status_lifetime_extension_blocked'
        using errcode = 'P0001';
    end if;
    return new;
  end if;

  return new;
end;
$$;

create or replace function public.status_visible_to(p_status_id uuid)
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select auth.uid() is not null
    and exists (
      select 1 from public.statuses s
      where s.id = p_status_id
        and s.expires_at > now()
        and (
          s.user_id = auth.uid()
          or (
            not exists (
              select 1 from public.blocked_users b
              where (b.blocker_id = auth.uid() and b.blocked_id = s.user_id)
                 or (b.blocked_id = auth.uid() and b.blocker_id = s.user_id)
            )
            and (
              s.privacy = 'everyone'
              or (s.privacy = 'contacts'
                  and public.shares_conversation(auth.uid(), s.user_id))
              or (s.privacy = 'followers' and exists (
                    select 1 from public.user_follows f
                    where f.follower_id = auth.uid()
                      and f.followed_id = s.user_id
                  ))
              or (s.privacy = 'close_friends' and exists (
                    select 1 from public.close_friend_members c
                    where c.owner_id = s.user_id and c.friend_id = auth.uid()
                  ))
            )
          )
        )
    );
$$;
revoke all on function public.status_visible_to(uuid) from public, anon;
grant execute on function public.status_visible_to(uuid)
  to authenticated, service_role;

-- Owner read access is retained for history; other viewers only receive active
-- statuses for which they are in the audience.
drop policy if exists "Users can view own statuses" on public.statuses;
drop policy if exists "Users can insert own statuses" on public.statuses;
drop policy if exists "Users can delete own statuses" on public.statuses;
drop policy if exists "Users read own statuses" on public.statuses;
drop policy if exists "Users read visible active statuses" on public.statuses;
drop policy if exists "Users create own statuses" on public.statuses;
drop policy if exists "Users delete own statuses" on public.statuses;
create policy "Users read own statuses"
  on public.statuses for select to authenticated
using (user_id = auth.uid());
create policy "Users read visible active statuses"
  on public.statuses for select to authenticated
using (public.status_visible_to(id));
create policy "Users create own statuses"
  on public.statuses for insert to authenticated
with check (user_id = auth.uid());
create policy "Users delete own statuses"
  on public.statuses for delete to authenticated
using (user_id = auth.uid());

-- Views are viewer-owned writes, but the insert must also prove that the
-- viewer can currently see the status. This includes close_friends, which the
-- older trigger omitted.
drop policy if exists "Users can insert own status views" on public.status_views;
drop policy if exists "Users can view own status views" on public.status_views;
drop policy if exists "Users record own status views" on public.status_views;
drop policy if exists "Owners read their status views" on public.status_views;
create policy "Users record own status views"
  on public.status_views for insert to authenticated
with check (
  viewer_id = auth.uid() and public.status_visible_to(status_id)
);
create policy "Owners read their status views"
  on public.status_views for select to authenticated
using (
  viewer_id = auth.uid()
  or exists (
    select 1 from public.statuses s
    where s.id = status_views.status_id and s.user_id = auth.uid()
  )
);

create or replace function public.validate_status_view()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_viewer uuid := auth.uid();
  v_owner uuid;
  v_expires timestamptz;
begin
  if TG_OP <> 'INSERT' then
    return new;
  end if;
  if v_viewer is null or new.viewer_id is distinct from v_viewer then
    raise exception 'viewer must be the current user' using errcode = '42501';
  end if;

  select s.user_id, s.expires_at into v_owner, v_expires
  from public.statuses s where s.id = new.status_id;
  if not found then
    raise exception 'status_not_found' using errcode = 'P0002';
  end if;
  if v_expires <= now() then
    raise exception 'status_expired' using errcode = 'P0003';
  end if;
  if v_owner <> v_viewer and not public.status_visible_to(new.status_id) then
    raise exception 'status_not_in_audience' using errcode = 'P0004';
  end if;
  return new;
end;
$$;
drop trigger if exists status_views_validate on public.status_views;
create trigger status_views_validate
  before insert on public.status_views
  for each row execute function public.validate_status_view();

-- Reactions use the same audience predicate for reads and writes. Deletes stay
-- owner-only so a user can always remove their own reaction, even after expiry.
drop policy if exists "Users read reactions on visible statuses"
  on public.status_reactions;
drop policy if exists "Users manage own reactions" on public.status_reactions;
drop policy if exists "Users insert own reactions" on public.status_reactions;
drop policy if exists "Users update own reactions" on public.status_reactions;
drop policy if exists "Users delete own reactions" on public.status_reactions;
create policy "Users read reactions on visible statuses"
  on public.status_reactions for select to authenticated
using (public.status_visible_to(status_id));
create policy "Users insert own reactions"
  on public.status_reactions for insert to authenticated
with check (
  user_id = auth.uid() and public.status_visible_to(status_id)
);
create policy "Users update own reactions"
  on public.status_reactions for update to authenticated
using (user_id = auth.uid())
with check (
  user_id = auth.uid() and public.status_visible_to(status_id)
);
create policy "Users delete own reactions"
  on public.status_reactions for delete to authenticated
using (user_id = auth.uid());

-- Private status media follows the status row, including expiry, blocks, and
-- close-friends/contact audience. The bucket remains private; signed URLs do
-- not bypass this policy.
drop policy if exists "Viewers read active status media" on storage.objects;
create policy "Viewers read active status media"
  on storage.objects for select to authenticated
using (
  bucket_id = 'status-media'
  and exists (
    select 1 from public.statuses s
    where s.media_path = storage.objects.name
      and (storage.foldername(storage.objects.name))[1] = s.user_id::text
      and public.status_visible_to(s.id)
  )
);

-- Keep only client-needed DML privileges. In particular, statuses and views
-- are not directly updatable by the Flutter client.
revoke all on public.statuses, public.status_views, public.status_reactions
  from public, anon, authenticated;
grant select, insert, delete on public.statuses to authenticated;
grant select, insert on public.status_views to authenticated;
grant select, insert, update, delete on public.status_reactions to authenticated;

notify pgrst, 'reload schema';
