---
sessionId: session-261129-181528-ayq5
---

# Requirements

### Overview & Goals
Add an operator-only web console for BRO system status and safe rotation of centrally managed AI provider keys, plus an AI chat for signed-in users. The provider key is never delivered to the Flutter client.

### Scope
- **In scope:** separate web console; system/provider health and aggregate usage status; write-only key rotation for `inference.dahl.global`; authenticated AI chat; per-user short-window rate limits, per-conversation caps, and daily usage budgets; user-controlled conversation persistence.
- **Out of scope:** end-user-supplied or per-user provider keys, exposing existing key values, direct client-to-provider calls, general user-account administration, and autonomous AI tools/actions.

### Functional Requirements
- Only explicitly provisioned operators may use admin operations. Require server-verified operator authorization and MFA for sensitive actions; hiding a page or route is not authorization.
- Operators can view credential configuration/status and aggregate health, usage, failure, and limit-hit indicators without seeing prompts or raw credentials.
- Operators can submit a replacement provider key once. The server stores it, records an audit event, and returns metadata only; never log or return the submitted value.
- Users can chat with the configured provider through BRO. The backend applies request-rate, per-chat, and daily-user limits before forwarding requests and provides understandable limit/error states.
- Users choose whether a conversation is saved. Saved conversations are user-owned and deletable; unsaved message content is not persisted.

### Non-Functional Requirements
Keep all provider credentials server-side; enforce authorization, quotas, and conversation ownership at the backend; redact secrets and chat content from logs; bound request size, output, and provider timeouts. Exact numeric quota thresholds are not specified yet and should be configurable server-side rather than invented in the client.

# Technical Design

### Current Implementation
- `lib/main.dart` initializes Supabase and defines the app's `GoRouter` routes. `lib/services/providers/edge_client.dart` provides an injectable `EdgeInvoker` and invokes Supabase Edge Functions using the signed-in client.
- `supabase/functions/call-turn/index.ts` verifies the bearer with `auth.getUser`, calls the quota RPC, and reads provider credentials only in the function runtime. `supabase/migrations/20261120120000_call_sessions.sql` defines the server-side `claim_bro_turn()` quota pattern and a private quota table.
- `supabase/functions/delete-account/index.ts` is an example of a privileged Edge Function: it validates the caller before using the server-only service role. `lib/services/supabase.dart` and `lib/screens/auth/mfa_challenge_screen.dart` contain the existing TOTP/AAL2 client flow.
- The code has circle-scoped administration but no app-wide operator role. `vercel.json` currently builds the Flutter web app; there is no separate admin frontend or AI chat feature.

### Key Decisions
- Keep the selected split boundary: a dedicated `ai-chat` Edge Function for user requests and a separate `ai-admin` Edge Function for operator actions. Both independently verify the caller; only the admin function can rotate credentials.
- Use Supabase Vault for centrally managed, runtime-readable provider credentials, reached only through narrowly scoped server-side database operations. Do not use a client-visible table or give the browser a Supabase management credential. Restrict access to decrypted secrets and never expose their values in admin responses.
- Implement the console as a separate Flutter Web entrypoint and Vercel project on a dedicated admin subdomain, separate from the consumer app's existing Vercel deployment. Backend checks remain authoritative even if the static console is publicly reachable; optional Vercel access protection is only an additional perimeter layer.
- Enforce short-window request rate, per-conversation cap, and daily per-user budget with atomic server-side quota reservations. Persist policy thresholds in backend configuration; expose usage/status in the console, not quota-editing controls in this MVP.
- Route chat through the provider's OpenAI-compatible chat-completions API at `inference.dahl.global`. Keep model selection server-allowlisted and confirm the provider's current model, streaming, and usage-reporting behavior during implementation.

### Proposed Changes
Add an app-wide operator allowlist in a private schema/table and a restricted database interface for rotating the active Vault secret and reading safe metadata. `ai-admin` validates the Supabase user, operator membership, and AAL2 for mutations; it records actor, operation, and timestamp in an audit table. Its status response contains provider connectivity/configuration and aggregate operational metrics only.

`ai-chat` verifies the user identity, atomically claims rate/session/daily quota, and only then calls the provider. It uses a configured provider key, strict message/output limits, timeouts, and safe error mapping. Store usage counters separately from transcripts so non-persisted chats can still be limited. When a user opts to save a conversation, persist messages under that user and enforce ownership with RLS; otherwise keep message content transient. Do not log prompts, completions, or keys.

Build admin views around status, key rotation, and rotation history, with a write-only key input cleared after submission. Add an AI chat view to the consumer app with a save-history choice, saved-conversation management, streaming or progressive rendering if supported, and clear quota feedback.

### Data Models / Contracts
- `POST /functions/v1/ai-chat`: authenticated user; bounded messages, conversation identifier, and save-history choice. Response provides assistant output/stream plus remaining-limit metadata; the user ID is derived from the verified token, never request JSON.
- `GET /functions/v1/ai-admin/status`: operator-only safe status and aggregate metrics; no secret values or conversation contents.
- `POST /functions/v1/ai-admin/keys/rotate`: operator-only new key submission; returns key version/label and rotation time only. Never return the submitted or previously stored value.
- Private backend records: operator allowlist; key metadata and audit events; per-user rate/daily usage counters and per-conversation counters; optionally saved conversations/messages with `user_id` ownership and RLS. Quota RPCs reserve before provider calls and settle reported usage afterward to reduce concurrent-limit bypass.

### File Structure
- Add `lib/admin_main.dart` and `lib/admin/` views/services for the separate console; add a distinct Flutter Web build target deployed as its own Vercel project on a dedicated admin subdomain, separate from the consumer build configured in `vercel.json`.
- Add `lib/screens/chat/ai_chat_screen.dart` and `lib/services/ai_chat_service.dart`, using `supabaseEdgeInvoke` from `lib/services/providers/edge_client.dart`.
- Add `supabase/functions/ai-admin/index.ts` and `supabase/functions/ai-chat/index.ts`, with isolated provider/quota helpers as useful.
- Add a `supabase/migrations/<timestamp>_ai_admin_chat.sql` migration for private authorization, Vault operations, audit, quota, and optional saved-chat records/RLS.

### Architecture Diagram
The console and chat use different backend trust paths. The admin function can mutate the central credential; the AI function can use it only after user identity and quota checks. Conversation storage is conditional on the user's save choice.

```mermaid
graph LR
 O[Admin console] --> AD[Admin Edge Function]
 C[Flutter AI chat] --> AI[AI Edge Function]
 AD --> G[Operator and MFA checks]
 G --> V[Vault key operations]
 AI --> Q[Auth and atomic quotas]
 Q --> V
 AI --> P[Dahl inference API]
 AI --> H[Opt-in chat storage]
```

### Risks
- Vault's decrypted-secret view is highly sensitive; grants and database helper functions must be reviewed so only trusted backend operations can read or rotate the key.
- Provider health, model IDs, streaming, and usage metadata may change; use documented endpoints and avoid logging provider payloads. Validate connectivity without routine paid generation where the provider offers a safe health/model endpoint.
- Quota thresholds and retention duration need concrete values before implementation. Keep them backend-configurable and use a cleanup policy for session counters and saved-chat deletion.

# Testing

### Validation Approach
Use local fixtures and stubbed provider HTTP calls; do not make test requests to the live inference service. Validate both backend authorization and Flutter presentation, with Supabase migration/RLS checks where the local project setup supports them.

### Key Scenarios
- Reject anonymous, non-operator, and non-AAL2 key-rotation calls; allow provisioned operators and verify rotations return metadata only.
- Confirm provider key material never appears in API responses, logs, status views, or Flutter assets.
- Exercise allowed and rejected AI requests at rate, conversation, and daily limits, including concurrent claims; confirm rejected requests do not reach the provider.
- Verify upstream errors/timeouts produce safe responses and usage is settled without recording prompts in metrics.
- Confirm saved conversations are visible/deletable only by their owner and opting out stores no message content.
- Confirm the separate console's UI guard is usable while backend authorization still blocks direct unauthorized calls.

# Delivery Steps

### ✓ Step 1: Establish operator authorization and safe key control
The backend has a private operator boundary, auditable key rotation, and safe system-status responses.
- Add the private operator allowlist, Vault access helpers, key metadata, and admin audit records in a Supabase migration.
- Implement `supabase/functions/ai-admin/index.ts` with verified user, operator, and AAL2 checks for mutations.
- Add write-only provider-key rotation and safe status endpoints; never return or log secret values.
- Add local Deno tests for authorization, secret redaction, and rotation outcomes.

### ✓ Step 2: Build the separate operator web console
Operators can sign in to a distinct web console, inspect safe system status, and rotate the central provider key.
- Add `lib/admin_main.dart` and focused `lib/admin/` screens/services using the existing Supabase session and Edge Function patterns.
- Provide status, credential metadata, and one-time key replacement UI; clear sensitive form state after submission.
- Configure a separate Flutter Web build and Vercel project for the console, using a dedicated admin subdomain rather than sharing the consumer app deployment in `vercel.json`.
- Add widget/service tests for loading, authorization-denied, successful rotation, and secret non-display states.

### ✓ Step 3: Implement the AI gateway and backend usage controls
Authenticated chat requests reach the provider only after atomic per-user rate, per-chat, and daily quota checks.
- Add `supabase/functions/ai-chat/index.ts` and a provider adapter for the documented Dahl chat-completions API, with model allowlisting, bounded payload/output, timeouts, and safe errors.
- Extend the migration with atomic quota reservation/settlement RPCs and counters for short-window rate, conversation cap, and daily user budget.
- Add optional user-owned conversation/message storage with RLS; keep unsaved message content transient and retain only minimum usage metadata.
- Extend admin status with aggregate request, error, and limit-hit metrics; test quotas, concurrency, ownership, and provider behavior using stubs.

### ✓ Step 4: Integrate AI chat into the consumer Flutter app
Signed-in users can chat with the AI, choose whether to save a conversation, and see clear usage-limit feedback.
- Add `lib/services/ai_chat_service.dart` using the injectable Edge Function boundary and add the chat UI under `lib/screens/chat/`.
- Implement save/unsaved conversation behavior, saved-history access/deletion, and progressive response rendering if supported by the provider contract.
- Present rate, per-chat, and daily-limit states without allowing the client to override enforcement.
- Add Flutter tests for request mapping, history choice, loading/error/limit states, and owner-visible saved conversations.

### * Step 5: Deploy the Supabase backend and admin console; push changes
Deploy the backend required by the admin console, publish the separate Vercel console, document manual CLI releases, then commit and push the authorized project changes.
- Verify Vercel CLI authentication, project linkage, build settings, and production environment configuration without exposing credentials.
- Validate and deploy the AI/admin migration and Edge Functions to the production Supabase project; leave operator access disabled until an operator account is provisioned.
- Deploy the admin console to its separate Vercel project and verify the resulting deployment URL.
- Document explicit Vercel CLI deployments; do not configure automatic GitHub deployment.
- Provision an operator only after receiving the exact Supabase Auth user UUID.
- Review the complete working tree, commit all user-authorized changes, and push to the configured remote without including secrets or generated artifacts.