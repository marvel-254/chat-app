-- Add style/background fields to statuses for text-status appearance persistence
-- Issue #251: Persist and expand text-status styling controls

alter table public.statuses
add column if not exists background_style text check (background_style in ('solid', 'gradient', 'none')),
add column if not exists background_color text check (background_color ~ '^#[0-9A-Fa-f]{6}$'),
add column if not exists text_align text check (text_align in ('center', 'left', 'right'));

-- Index for filtering by background style
create index if not exists idx_statuses_background_style on public.statuses(background_style);

-- Update the StatusPost model in Dart to include these fields
-- The createStatus RPC will be updated to accept these fields
-- The watchStatuses stream will naturally include them