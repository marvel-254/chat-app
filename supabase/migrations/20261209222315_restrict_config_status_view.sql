-- Restrict supabase_config_status view: remove anon access, make invoker-safe
-- Issue #255: [Security] Verify and restrict the public Supabase config status view
-- The view was granted SELECT to anon, making database metadata publicly accessible.
-- It only exposes structural counts (table/policy/function counts, trigger existence),
-- not user data, but should not be public. Restrict to authenticated only and
-- use security_invoker so it runs with caller's permissions.

drop view if exists public.supabase_config_status;
create or replace view public.supabase_config_status
with (security_barrier = true, security_invoker = true) as
select
  current_database() as database_name,
  current_user as connected_user,
  now() as checked_at,
  (select count(*) from information_schema.tables where table_schema = 'public') as table_count,
  (select count(*) from pg_policy p join pg_class c on p.polrelid = c.oid join pg_namespace n on c.relnamespace = n.oid where n.nspname = 'public') as policy_count,
  (select count(*) from pg_proc p join pg_namespace n on p.pronamespace = n.oid where n.nspname = 'public') as function_count,
  (select count(*) from pg_tables t join pg_class c on c.relname = t.tablename where t.schemaname = 'public' and c.relrowsecurity) as rls_enabled_tables,
  (select count(*) from pg_trigger where tgrelid = 'auth.users'::regclass and tgname = 'on_auth_user_created') as profile_trigger_exists;

-- Revoke from anon, grant only to authenticated
revoke all on public.supabase_config_status from public, anon;
grant select on public.supabase_config_status to authenticated;

comment on view public.supabase_config_status is
'SECURITY INVOKER view (security_invoker=true) with security_barrier=true.
Exposes database structural metadata (counts of tables/policies/functions, RLS status).
Restricted to authenticated users only. Used for health checks and debugging.';