---
sessionId: session-261129-181528-ayq5
---

# Requirements

### Overview & Goals
Fix BRO's current plaintext chat round trip so recipients see the text the sender sent, remove any misleading end-to-end-encryption banner, and prevent stale web bundles from keeping the obsolete UI or send behavior active.

### Scope
- **In scope:** content-format-aware message rendering for threads and conversation previews; regression coverage for plaintext and historical ciphertext; PWA release-cache invalidation; accurate messaging security documentation.
- **Out of scope:** restoring Signal E2EE, attempting server-side decryption, recovering old ciphertext without the original device keys, or changing unrelated admin/AI features.

### Functional Requirements
- New messages continue to be sent and stored as `legacy_plaintext`; a recipient sees the exact submitted text in the thread and preview.
- Rendering uses `content_format` rather than treating message text prefixes alone as proof of encryption. Historical Signal ciphertext remains a clear unavailable-message placeholder and is never shown raw or silently converted to fabricated plaintext.
- Remove the obsolete E2EE notice from any active UI/build artifact. No matching notice exists in the current repository, so the web build must invalidate stale PWA caches and verification must distinguish a cached/old client from current source.
- Current messaging copy and architecture documentation must not claim that chat is end-to-end encrypted; the server-readable plaintext limitation remains explicit.

### Non-Functional Requirements
Preserve the existing database authorization and message ownership rules. Do not send message content to logs, add a server decryption key, or make production changes as part of local validation. Clearly disclose that new chat messages are readable by the service operator and that historical Signal ciphertext may be unrecoverable.

# Technical Design

### Current Implementation
- `lib/services/supabase.dart` routes sends through `sendMessageWithReply()`, which writes `LegacyMessageCodec.plaintext`; `lib/services/message_safety.dart` inserts the content and `content_format` into `messages`.
- The same service's `displayContent()` currently identifies ciphertext from `sig1:`/`sig2:` prefixes alone. `watchMessages()` and `_formatConversationPreviews()` both call it without consulting the row's `content_format`, so ordinary plaintext with such a prefix is incorrectly hidden and older Signal envelopes cannot be decrypted by the current client.
- `supabase/migrations/20261129200000_plaintext_chat.sql` removed the prior Signal-only insert requirement. The repository has no active Signal receive/decrypt implementation; `README.md` and `SECURITY.md` correctly say legacy chat is not E2EE, while `docs/E2EE_ARCHITECTURE.md` still describes Signal sending as current.
- No E2EE banner string exists in the repository. `web/index.html` registers `web/service-worker.js`; that worker uses fixed cache key `bro-pwa-v4` and stale-while-revalidate for `main.dart.js`, and `scripts/build.sh` copies it without injecting a release-specific cache version.
- `test/legacy_messaging_test.dart` tests the historical codec but not the active `Supa.displayContent()` behavior or the thread/preview mapping.

### Key Decisions
- Keep the user's selected plaintext delivery model: new messages remain server-readable and are rendered as entered; do not restore Signal encryption or attempt to decrypt old envelopes on the server.
- Make message display format-aware and use the same presentation rule in live threads and previews. Only known historical encrypted rows receive the unavailable-ciphertext placeholder; legitimate plaintext is never suppressed just because its text resembles an envelope prefix.
- Version the PWA cache from the app release/build identifier so a deployed update replaces stale bundles. The visible notice is absent from current source; remove it from any stale/generated active surface found during build verification rather than adding a new banner component.
- Update the obsolete E2EE architecture record to describe the current plaintext state and historical ciphertext limitation; preserve `README.md` and `SECURITY.md`'s accurate security disclosure.

### Proposed Changes
Change the shared display helper in `lib/services/supabase.dart` to accept both content and `content_format`. Pass the format from database rows through `watchMessages()` and preview formatting, retaining a clear placeholder for known historical Signal ciphertext while returning `legacy_plaintext` unchanged. Keep the existing send contract and database migration behavior unchanged.

Make the web build inject a release identifier into `web/service-worker.js` (or otherwise derive its cache key from the release) so activation deletes old BRO caches and the current Dart bundle is used. Update `docs/E2EE_ARCHITECTURE.md` so it no longer claims the disabled Signal send path is active. Do not deploy or alter production data in this work.

### Data Models / Contracts
- `messages.content` remains the exact user-entered text for new messages, and `messages.content_format` remains `legacy_plaintext` as established by `LegacyMessageCodec.plaintext`.
- Display mapping receives `(content, content_format)`: current plaintext renders verbatim; known historical Signal ciphertext renders a non-decryptable-history placeholder; unsupported or malformed formats must not be mislabeled as readable plaintext.

### File Structure
- Modify `lib/services/supabase.dart` for format-aware display in conversation previews and realtime message rows.
- Add focused regression coverage under `test/` alongside `test/legacy_messaging_test.dart`.
- Modify `web/service-worker.js` and `scripts/build.sh` to release-version the web cache; adjust `web/index.html` only if build verification finds a source-level banner or registration change is needed.
- Update `docs/E2EE_ARCHITECTURE.md` to make the current chat security model explicit.

### Architecture Diagram
New messages follow the existing plaintext client-to-database path; the format-aware UI reads the stored format before deciding whether content can be shown. Versioned PWA caches ensure recipients receive the updated display logic instead of a stale bundle.

```mermaid
graph LR
 S[Sender Flutter client] -->|legacy_plaintext| DB[Supabase messages]
 DB --> R[Recipient Supa service]
 R --> F[Format-aware display]
 W[Release build] --> C[Versioned PWA cache]
 C --> R
```

### Risks
- Existing `signal_v1` records do not become readable merely by changing current code; without original device session keys, they remain unavailable and must not be rewritten as plaintext.
- A PWA worker update may take a reload or reopen to take effect; already installed Android/iOS builds also require a new client release before users see the corrected UI.

# Testing

### Validation Approach
Use Flutter unit/widget tests and a local release build; do not connect to production Supabase or infer old message contents. Verify the DB row contract with fixtures and confirm generated web assets carry a changed cache version and no E2EE banner claim.

### Key Scenarios
- A newly sent plaintext message persists with `legacy_plaintext` and renders verbatim for the recipient in both the chat thread and conversation preview.
- A legitimate plaintext message beginning with `sig1:` or `sig2:` remains readable; known historical Signal ciphertext remains a clearly labeled unavailable message rather than raw ciphertext.
- Existing message validation, expiration, reply previews, and optimistic outbox behavior remain unchanged.
- A release build gets a cache key distinct from the previous release, old `bro-pwa-*` caches are removed on activation, and no active built UI contains the obsolete E2EE banner.
- Confirm documentation does not claim that current chat is end-to-end encrypted.

# Delivery Steps

### ✓ Step 1: Make message rendering respect the stored content format
Current plaintext messages and previews display exactly as sent, while historical ciphertext remains explicitly unavailable and the mapping is covered by regression tests.
- Update `Supa.displayContent()` in `lib/services/supabase.dart` to receive `content_format` and classify plaintext independently of prefix-looking message text.
- Pass each row's `content_format` through `watchMessages()` and conversation preview formatting.
- Add focused tests for ordinary plaintext, plaintext beginning with `sig1:`/`sig2:`, and historical Signal ciphertext placeholders.
- Preserve the existing `sendMessageWithReply()` plaintext contract and message ownership, expiry, and outbox flows.
- Validate thread, preview, reply-preview, and realtime row mapping with local fixtures; run the focused Flutter messaging and chat widget tests.

### ! Step 2: Invalidate stale web clients and remove outdated encryption claims
New web releases replace old PWA bundles, and current documentation/UI no longer describes plaintext chat as end-to-end encrypted.
- Version the cache in `web/service-worker.js` using the release/build identifier injected by `scripts/build.sh`; ensure activation deletes prior BRO caches.
- Build the consumer web app and inspect its generated assets for the obsolete banner; the current source has no matching text, so do not add a redundant UI change if it is only in an old cached bundle.
- Update `docs/E2EE_ARCHITECTURE.md` to distinguish the disabled Signal design from current server-readable plaintext chat and the unavailable historical ciphertext records.
- Verify the release build gets a distinct cache key, old `bro-pwa-*` caches are removed, and no active built UI contains false E2EE claims.
- Verify client version/build metadata is advanced as needed for a fresh web/native release; do not publish to production without deployment authorization.
- Do not attempt to decrypt or rewrite historic Signal ciphertext or contact production services.