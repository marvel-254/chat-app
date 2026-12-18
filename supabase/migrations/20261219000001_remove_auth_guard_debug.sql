-- Remove an unauthenticated diagnostic RPC that exposed auth lockout emails.
drop function if exists public.auth_guard_debug(text);
