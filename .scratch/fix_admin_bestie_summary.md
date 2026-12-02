# Fix Admin Bestie — Summary

## What was done

Connected the external admin console (https://bro-admin-console.vercel.app/) to the BRO chat app's Bestie AI system through a shared Supabase backend, enabling admin to manage AI provider API keys, quotas, and usage in real time.

## Changes

### 1. New database migration
**`supabase/migrations/20261203022249_provider_configs.sql`**

- `private.provider_configs` — multi-provider config table (id, provider, name, endpoint_url, model_name, api_key_secret_id→vault, enabled, quota_limit, quota_used, quota_reset_day, priority, config).
- `private.provider_usage_daily` — daily per-provider usage counters.
- `private.provider_admin_audit` — append-only audit log (create/update/delete/rotate_key/toggle_enabled/reset_quota).
- RLS: only `auth.jwt()->>'email' = 'kipkiruigideon890@gmail.com'` can access all three tables.
- RPCs (all re-verify the admin email inside the function body, and are `security definer`):
  - `ai_admin_list_providers()` — provider list + last-30-day usage, keys masked.
  - `ai_admin_create_provider(...)` — creates a vault secret + config row.
  - `ai_admin_update_provider(...)` — partial updates; rotates vault key when a new key is supplied.
  - `ai_admin_delete_provider(...)` — deletes config (audit + usage cascade).
  - `ai_admin_reset_provider_quota(...)` — zeroes `quota_used`.
  - `private.ai_chat_get_provider_config()` — service-role-only: returns highest-priority enabled provider config with decrypted key.
  - `private.ai_chat_increment_provider_usage(uuid, boolean)` — service-role-only: increments quota + daily counters, enforces monthly quota.
- Seeds a default enabled **Dahl** provider (`inference.dahl.global`, `MiniMaxAI/MiniMax-M2.7`, 10k/mo).

### 2. `ai-chat` edge function — reads config from DB
**`supabase/functions/ai-chat/`**

- `handler.ts`: `ChatDependencies` now uses `getProviderConfig()` (returns full `ProviderConfig` incl. endpoint/model/key) + new `recordUsage(providerId, succeeded)`; `complete()` takes the config.
- `index.ts`: resolves the active provider config from the DB (via `ai_chat_get_provider_config`), dispatches the request through a generic OpenAI-compatible completer built from the admin-configured endpoint/model, and records usage after each successful completion (failure to record usage is non-fatal).
- `dahl_provider.ts`: added `createGenericCompleter(endpoint, model)` which works for Dahl and any OpenAI-style endpoint.
- Tests updated and passing.

### 3. `ai-admin` edge function — provider management API for the console
**`supabase/functions/ai-admin/`**

- `handler.ts` rewritten with clean routes:
  - `GET  /providers` → list
  - `POST /providers/create` → create
  - `POST /providers/update` → update (body `providerId` + changed fields)
  - `POST /providers/delete` → delete (body `providerId`)
  - `POST /providers/reset-quota` → reset (body `providerId`)
- Auth: Supabase JWT + admin-email check (`kipkiruigideon890@gmail.com`).
- `index.ts` wired to the new RPCs.
- Tests updated and passing.

### 4. Documentation
**`.scratch/admin_bestie_integration_plan.md`** — full design: architecture diagram, schema, RPC contract for the admin console (ready to build against), auth model, seeded provider, and setup checklist.

## Verification
- `deno check` passes on all four modified edge-function files.
- `deno test` passes: **22/22** tests across `ai-chat` (14) and `ai-admin` (8).

## Not changed / out of scope
- The external admin console repo (not modified — consumed the RPC contract instead).
- Flutter app code (no client changes required; the `ai-chat` edge function interface is unchanged at the HTTP level).
- Existing singleton key state tables remain untouched (no data migration required; the seed only inserts if the new table is empty).

## Local commit
Committed locally only (not pushed).
