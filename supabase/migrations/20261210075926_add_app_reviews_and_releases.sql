-- Add app reviews table for user-submitted reviews
-- Issue #266: Add About App release details and private review submission

-- Admin role column on profiles (used by moderation policies)
alter table public.profiles
  add column if not exists role text not null default 'user'
  check (role in ('user', 'admin'));

create table if not exists public.app_reviews (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  rating smallint not null check (rating >= 1 and rating <= 5),
  text text not null check (length(btrim(text)) between 1 and 1000),
  consent_public_testimonial boolean not null default false,
  moderation_status text not null default 'pending'
    check (moderation_status in ('pending', 'approved', 'rejected')),
  moderated_by uuid references auth.users(id) on delete set null,
  moderated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id)
);

create index if not exists idx_app_reviews_user_id on public.app_reviews(user_id);
create index if not exists idx_app_reviews_moderation_status on public.app_reviews(moderation_status);
create index if not exists idx_app_reviews_created_at on public.app_reviews(created_at desc);

alter table public.app_reviews enable row level security;

-- Users can view their own reviews (including pending)
create policy "Users can view own reviews"
  on public.app_reviews for select to authenticated
  using (user_id = auth.uid());

-- Users can insert their own reviews (pending status)
create policy "Users can submit own reviews"
  on public.app_reviews for insert to authenticated
  with check (
    user_id = auth.uid()
    and moderation_status = 'pending'
    and moderated_by is null
    and moderated_at is null
  );

-- Users can update their own pending reviews (rating, text, consent)
drop policy if exists "Users can update own pending reviews" on public.app_reviews;
create policy "Users can update own pending reviews"
  on public.app_reviews for update to authenticated
  using (user_id = auth.uid() and moderation_status = 'pending')
  with check (
    user_id = auth.uid()
    and moderation_status = 'pending'
    and moderated_by is null
    and moderated_at is null
  );

-- Users can delete their own pending reviews
drop policy if exists "Users can delete own pending reviews" on public.app_reviews;
create policy "Users can delete own pending reviews"
  on public.app_reviews for delete to authenticated
  using (user_id = auth.uid() and moderation_status = 'pending');

-- Admins can view all reviews
create policy "Admins can view all reviews"
  on public.app_reviews for select to authenticated
  using (
    exists (
      select 1 from public.profiles
      where id = auth.uid()
        and role = 'admin'
    )
  );

-- Admins can update moderation status
create policy "Admins can moderate reviews"
  on public.app_reviews for update to authenticated
  using (
    exists (
      select 1 from public.profiles
      where id = auth.uid()
        and role = 'admin'
    )
  )
  with check (
    exists (
      select 1 from public.profiles
      where id = auth.uid()
        and role = 'admin'
    )
  );

-- Function to submit a review
create or replace function public.submit_app_review(
  p_rating smallint,
  p_text text default null,
  p_consent_public_testimonial boolean default false
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication is required to submit a review';
  end if;

  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'Rating must be between 1 and 5';
  end if;

  if p_text is null or length(btrim(p_text)) = 0 or length(btrim(p_text)) > 1000 then
    raise exception 'Review text must contain between 1 and 1000 characters';
  end if;

  insert into public.app_reviews (user_id, rating, text, consent_public_testimonial, moderation_status)
  values (auth.uid(), p_rating, btrim(p_text), p_consent_public_testimonial, 'pending')
  on conflict (user_id) do update
    set rating = excluded.rating,
        text = excluded.text,
        consent_public_testimonial = excluded.consent_public_testimonial,
        moderation_status = 'pending',
        moderated_by = null,
        moderated_at = null,
        updated_at = now()
    where app_reviews.moderation_status = 'pending';

  if not found then
    raise exception 'This review has already been moderated';
  end if;
end;
$$;

grant execute on function public.submit_app_review(smallint, text, boolean) to authenticated;

-- Function to get the latest GitHub release info
create or replace function public.get_latest_github_release()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_response jsonb;
  v_release jsonb;
begin
  -- This would typically call out to GitHub API
  -- For now, return a placeholder - actual implementation would use http extension
  -- or be populated by a scheduled job
  return jsonb_build_object(
    'tag_name', '',
    'name', '',
    'body', '',
    'published_at', null,
    'html_url', ''
  );
end;
$$;

grant execute on function public.get_latest_github_release() to authenticated;

-- Table to store cached release info
create table if not exists public.app_releases (
  id uuid primary key default gen_random_uuid(),
  tag_name text not null,
  name text,
  body text,
  published_at timestamptz,
  html_url text,
  fetched_at timestamptz not null default now(),
  unique (tag_name)
);

create index if not exists idx_app_releases_fetched_at on public.app_releases(fetched_at desc);

alter table public.app_releases enable row level security;

create policy "Authenticated users can view releases"
  on public.app_releases for select to authenticated
  using (true);

create policy "Admins can manage releases"
  on public.app_releases for all to authenticated
  using (
    exists (
      select 1 from public.profiles
      where id = auth.uid()
        and role = 'admin'
    )
  )
  with check (
    exists (
      select 1 from public.profiles
      where id = auth.uid()
        and role = 'admin'
    )
  );

-- Function to fetch and cache latest release
create or replace function public.fetch_and_cache_latest_release()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_release jsonb;
  v_existing jsonb;
begin
  -- In a real implementation, this would call GitHub API
  -- For now, return cached release if available
  select to_jsonb(r) into v_existing
  from public.app_releases r
  order by r.fetched_at desc
  limit 1;

  if v_existing is not null then
    return v_existing;
  end if;

  return jsonb_build_object(
    'tag_name', '',
    'name', '',
    'body', '',
    'published_at', null,
    'html_url', ''
  );
end;
$$;

grant execute on function public.fetch_and_cache_latest_release() to authenticated;