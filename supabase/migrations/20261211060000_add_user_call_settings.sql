-- Migration: add user_call_settings table for noise suppression and background blur preferences
-- Issue: #232 Noise suppression, #236 Background blur

create table if not exists public.user_call_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  noise_suppression boolean not null default true,
  background_blur boolean not null default true,
  updated_at timestamptz not null default now()
);

alter table public.user_call_settings enable row level security;

-- Users can read their own settings
create policy "User can read own call settings"
  on public.user_call_settings
  for select
  using (auth.uid() = user_id);

-- Users can insert their own settings
create policy "User can insert own call settings"
  on public.user_call_settings
  for insert
  with check (auth.uid() = user_id);

-- Users can update their own settings
create policy "User can update own call settings"
  on public.user_call_settings
  for update
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);