# Admin Console + Bestie AI Integration Plan

## Overview

This document describes how the **external admin console** (https://bro-admin-console.vercel.app/) integrates with the BRO chat app's Bestie AI system through a shared Supabase backend.

## Architecture

```
┌─────────────────────┐         ┌──────────────────────────┐
│  Admin Console      │         │  BRO Chat App (Flutter)  │
│  (Vercel, external) │         │                          │
│  - Provider CRUD    │         │  - Bestie AI chat UI     │
│  - Usage dashboard  │         │  - ai_chat_service.dart  │
│  - Auth (Supabase)  │         │                          │
└─────────┬───────────┘         └──────────┬───────────────┘
          │                                │
          │  Supabase JS client            │  Edge function invoke
          │  (anon key + user JWT)         │
          ▼                                ▼
┌─────────────────────────────────────────────────────────────┐
│                    Supabase (shared backend)                │
│                                                             │
│  ┌─────────────────────┐      ┌──────────────────────────┐  │
│  │ Edge Functions      │      │ Database (private schema)│  │
│  │                     │      │                          │  │
│  │ /ai-admin           │◄────►│ private.provider_configs │  │
│  │  - list providers   │      │ private.provider_usage_  │  │
│  │  - create/update    │      │   daily                  │  │
│  │  - delete           │      │ private.provider_admin_  │  │
│  │  - reset quota      │      │   audit                  │  │
│  │                     │      │                          │  │
│  │ /ai-chat            │      │ Vault (encrypted keys)   │  │
│  │  - reads provider   │      │                          │  │
│  │    config from DB   │      │                          │  │
│  │  - increments usage │      │                          │  │
│  └─────────────────────┘      └──────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

## Design Decision: Option A (Shared Supabase DB)

The admin console writes directly to Supabase tables/RPCs; the `ai-chat` edge function reads the same configuration. This avoids exposing any REST API from the Flutter app and keeps the trust boundary inside Supabase.

## Database Schema

### `private.provider_configs`
The core table. One row per configured AI provider.

| Column | Type | Notes |
|--------|------|-------|
| `id` | uuid PK | Generated |
| `provider` | text | One of `dahl`, `openai`, `anthropic`, `custom` |
| `name` | text | Display name |
| `endpoint_url` | text | Must be `https?://` URL |
| `model_name` | text | Model identifier |
| `api_key_secret_id` | uuid | FK to `vault.secrets` (encrypted) |
| `enabled` | boolean | Toggle provider on/off |
| `quota_limit` | bigint | Monthly request quota |
| `quota_used` | bigint | Requests consumed this cycle |
| `quota_reset_day` | smallint | Day of month to reset quota (1–28) |
| `priority` | smallint | Lower = higher priority (fallback order) |
| `config` | jsonb | Provider-specific settings (temperature, max_tokens…) |

### `private.provider_usage_daily`
Daily per-provider usage counters, written by `ai_chat_increment_provider_usage`.

### `private.provider_admin_audit`
Append-only log of admin actions (`create`, `update`, `delete`, `rotate_key`, `toggle_enabled`, `reset_quota`).

## Admin Authentication

- **RLS**: `provider_configs`, `provider_usage_daily`, and `provider_admin_audit` only allow `SELECT`/writes to sessions whose `auth.jwt()->>'email'` equals `kipkiruigideon890@gmail.com`.
- **RPC guardrails**: All `ai_admin_*` RPC functions re-check the admin email inside the function body (defense in depth — RLS alone isn't enough for `security definer` functions).
- **API keys** are stored in the Supabase Vault (encrypted at rest), never returned to the admin console (only `has_key: true/false`).

## RPC Contract for the Admin Console

All functions require an authenticated Supabase session for the admin email.

### `ai_admin_list_providers() → jsonb`
Returns `{ providers: [...], recent_usage: [...] }`. Each provider includes `quota_limit`, `quota_used`, `quota_remaining`, `enabled`, `has_key` (never the key itself). `recent_usage` covers the last 30 days.

### `ai_admin_create_provider(provider, name, endpoint_url, model_name, api_key, enabled?, quota_limit?, priority?, config?) → jsonb`
Creates a vault secret for the key and inserts the config row. Returns the new provider (no key material).

### `ai_admin_update_provider(provider_id, name?, endpoint_url?, model_name?, api_key?, enabled?, quota_limit?, priority?, config?) → jsonb`
Partial update. If `api_key` is provided, the vault secret is rotated and a `rotate_key` audit entry is written.

### `ai_admin_delete_provider(provider_id) → jsonb`
Deletes the config row (usage rows cascade). Writes a `delete` audit entry.

### `ai_admin_reset_provider_quota(provider_id) → jsonb`
Sets `quota_used = 0`. Writes a `reset_quota` audit entry.

## Edge Function Changes

### `ai-chat`
- `getProviderKey()` replaced by `getProviderConfig()` — reads the highest-priority enabled provider via `ai_chat_get_provider_config()` (service-role only), including the decrypted vault key, model, and endpoint.
- New `recordUsage(providerId, succeeded)` dependency — calls `ai_chat_increment_provider_usage` after a successful completion. Failures to record usage are swallowed so they don't break the chat response.
- `complete()` now receives the full `ProviderConfig` and dispatches to the right completer (currently the generic OpenAI-compatible completer, which covers Dahl and any OpenAI-style endpoint).

### `ai-admin`
- Rewritten to expose provider management routes consumed by the admin console:
  - `GET  /providers` — list
  - `POST /providers/create` — create
  - `POST /providers/update` — update (by `providerId` in body)
  - `POST /providers/delete` — delete (by `providerId` in body)
  - `POST /providers/reset-quota` — reset quota (by `providerId` in body)
- Auth: Supabase JWT + admin-email check (`isAuthorizedAdmin`).

## Admin Console Setup Checklist (external repo)

1. Install `@supabase/supabase-js` and point it at the BRO project URL + anon key.
2. Sign in the admin user (`kipkiruigideon890@gmail.com`) with Supabase Auth.
3. Provider management UI:
   - `supabase.rpc('ai_admin_list_providers')` for the dashboard.
   - `supabase.rpc('ai_admin_create_provider', {...})` for adding keys.
   - `supabase.rpc('ai_admin_update_provider', { p_provider_id, ... })` for edits/toggles.
   - `supabase.rpc('ai_admin_delete_provider', { p_provider_id })`.
   - `supabase.rpc('ai_admin_reset_provider_quota', { p_provider_id })`.
4. Real-time usage: poll `ai_admin_list_providers` (or subscribe to `provider_usage_daily` changes via Supabase Realtime if exposed).
5. RLS enforces that only the admin email sees any of this data, even if the anon key leaks.

## Seeded Provider

The migration seeds one enabled provider row for **Dahl Inference** (`https://inference.dahl.global/v1/chat/completions`, model `MiniMaxAI/MiniMax-M2.7`) with a 10,000/month quota. The API key itself must be set through the admin console (`ai_admin_update_provider` with `api_key`) or directly via the vault.

## Security Notes

- API keys live only in `vault.secrets`; the edge function fetches the decrypted value server-side per request via `ai_chat_get_provider_config()` (service-role only).
- `private.*` tables are fully revoked from `public`, `anon`, `authenticated`, and `service_role`; grants are explicit.
- Quota enforcement happens inside `ai_chat_increment_provider_usage` — a provider over its monthly quota raises `55000`, which the edge function surfaces as a 503.
- Audit trail is append-only (no `update`/`delete` grants).
