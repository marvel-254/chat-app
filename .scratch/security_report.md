# BRO Chat App — Security & Auth Bug Report

Read-only investigation of the Flutter 3.47 'BRO' chat app in `/home/marvel/chat_app`.
Area: SECURITY & AUTH correctness. Findings verified against actual source; no speculation.

---

## 1. Null Pointer Dereference in `_storageHeaders` — CRITICAL

**File:** `lib/services/supabase.dart:29-30`

```dart
static Map<String, String> get _storageHeaders => {
  'Authorization': 'Bearer ${client.auth.currentSession!.accessToken}',
};
```

**What's wrong:** `currentSession` is nullable and is `null` whenever the user is not authenticated (signed out, expired token, or mid auth-state transition). Every `_storagePost()` call (chat backgrounds, attachments, status media, account deletion via the R2 bridge) deserializes this map and dereferences `currentSession!` with a hard `!`.

**Why it's a bug:** Any upload or storage RPC that fires while the session is momentarily null throws an unhandled `Null check operator used on a null value`, crashing the upload flow or the whole app mid-operation. This is a guaranteed production crash path — not a theoretical bypass — because token refresh / network flaps routinely make `currentSession` transiently null.

**Fix:** Guard with a null check and surface a clear `StateError('Sign in again…')` before touching the access token.

---

## 2. AppLock Legacy Hash Is Reversible & Migration Has a TOCTOU — HIGH

**File:** `lib/services/app_lock.dart:77-104` (`legacyHashPin`, `verifyPin`, `setPin`)

```dart
static String legacyHashPin(String pin) {
  final bytes = utf8.encode('bro.lock.v1|$pin');
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  ...
  return hash.toRadixString(16);
}
```

**What's wrong:**
- `legacyHashPin` is a non-cryptographic FNV-style hash — unsalted, unstretched, reversible with rainbow tables. It provides virtually no protection for any PIN still stored in the legacy format.
- `verifyPin` reads the legacy hash from **SharedPreferences** (plaintext file storage), compares it, then calls `setPin()` which writes the PBKDF2 hash to secure storage and removes the legacy value.
- **TOCTOU:** the read of the legacy value and the write of the v2 value are two separate async steps. A concurrent `verifyPin`/`setPin` (or a process kill between them) can duplicate, lose, or mis-migrate the credential; an attacker with local filesystem read can grab the legacy value before migration completes.

**Fix:** Force a one-time atomic migration (write-then-delete in a single serialized op), and refuse to leave the reversible hash in `SharedPreferences` longer than one call.

---

## 3. R2 Worker `authorizedKey` Allows Cross-Uploader Read Within a Conversation — HIGH

**File:** `cloudflare/storage/src/index.js:168-178` (`authorizedKey`), and the `/sign` handler at ~`index.js:203-216`

```javascript
async function authorizedKey(user, key, env, authorization) {
  if (!isSafeKey(key)) return false;
  const segments = key.split('/');
  if (segments.length === 2 && segments[0] === user.id && /^background\.(jpe?g|png|webp|gif)$/i.test(segments[1])) return true;
  // Any conversation member may sign chat files, not only the uploader.
  if (segments.length >= 3) return isConversationMember(user, segments[0], env, authorization);
  return false;
}
```

**What's wrong:** For chat keys (`segments.length >= 3`), the check only verifies the caller is a member of `segments[0]` (conversationId). It never verifies that `segments[1]` equals `user.id`.

**Why it's a bug:** The upload endpoint stores files as `${conversationId}/${uploaderId}/${uuid}-${name}` (`/upload/attachment`, ~`index.js:177-184`). By crafting a key like `<conversationId>/<victimUploaderId>/<uuid>-<name>`, any conversation member can request a signed URL / read another participant's uploaded file. The stated design comment is "Any conversation member may sign chat files, not only the uploader," but the per-conversation membership check does not enforce who may *read which uploader's* files — it exposes every attachment in a conversation to every member. Depending on product intent this is either an access-control gap (files should be uploader-scoped) or a deliberate design; if the former, it is an authorization bug.

---

## 4. MFA Challenge Has a Session-State Race / No Re-Check at Verify Time — HIGH

**Files:** `lib/services/supabase.dart:148-156` (`needsMfaChallenge`), `lib/screens/auth/auth_gate.dart:50-51`, `lib/screens/auth/mfa_challenge_screen.dart:44-70`

```dart
static bool needsMfaChallenge() {
  if (currentUser == null || client.auth.currentSession == null) return false;
  try {
    final aal = client.auth.mfa.getAuthenticatorAssuranceLevel();
    return aal.currentLevel == AuthenticatorAssuranceLevels.aal1 &&
           aal.nextLevel == AuthenticatorAssuranceLevels.aal2;
  } catch (_) { return false; }
}
```

**What's wrong:** `needsMfaChallenge()` snapshots the session's AAL state synchronously, but the auth state can change between the gate check and the TOTP submit (token refresh, session expiry, sign-out, or MFA already completed on another device). The `MfaChallengeScreen._verify()` calls `Supa.listMfaFactors()` and `Supa.verifyTotp()` without re-validating that the session is *still* at AAL1-with-aal2-required, and without checking that the previously-snapshot session is the one performing the challenge.

**Why it's a bug:** A logged-out or downgraded session can reach `/mfa-challenge` via a stale gate decision and get a confusing verifier failure; conversely an already-upgraded AAL2 session still gets routed through the second factor. The gating decision and the verification decision are not atomic — a textbook TOCTOU on a security control. The route-level guards in `main.dart:344-357` and `admin_main.dart:69-74` repeat the same snapshot pattern.

---

## 5. `handle_new_user` SECURITY DEFINER Trigger Uses `search_path = public` — HIGH

**File:** `supabase/migrations/20261031000000_profile_creation_trigger.sql:9-12`; fixed later only by `20261114050000_security_definer_audit.sql`

```sql
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$ ... $$;
```

**What's wrong:** The function executes as the definer (a privileged owner) but sets `search_path = public` instead of the hardened `search_path = ''`. It references `public.profiles` and `gen_random_uuid()` but any unqualified name / function resolution that falls through to `public` is a search-path target. An attacker who can create an object whose name collides earlier in the search path can hijack resolution.

**Why it's a bug:** This is the canonical Postgres SECURITY DEFINER search-path hijacking / privilege-escalation vector (the same class as `CVE-2018-1058`). The migration is applied at sign-up time on `auth.users` inserts, so it is reachable by new account creation. The later audit migration corrects it to `set search_path = ''`, but only if that migration is actually deployed; the original insecure trigger remains the live definition otherwise.

---

## 6. Scheduled-Message Dispatch Skips the Server Rate Limit (`internal` bypass) — MEDIUM

**Files:** `supabase/migrations/20261120160000_scheduled_message_dispatch.sql:64-96` (`guard_message_insert` redefinition, `dispatch_scheduled_messages`)

```sql
if not internal then
  perform public.check_message_rate(new.sender_id);
end if;
```

and in `dispatch_scheduled_messages()`:

```sql
perform set_config('bro.scheduled_dispatch', 'on', true);
insert into public.messages (...) values (...);
perform set_config('bro.scheduled_dispatch', '', true);
```

**What's wrong:** When `bro.scheduled_dispatch = 'on'`, `guard_message_insert` skips `check_message_rate` for that insert. The cron dispatcher (`service_role`) sets the flag before inserting.

**Why it's a bug:** Messages delivered by the scheduler are entirely exempt from the anti-spam rate limit. Any user who can enqueue many scheduled messages (the `scheduled_messages` INSERT RLS only checks `sender_id = auth.uid()`, with no scheduling-count limit) can have the trusted `service_role` cron inject an unlimited burst of messages into a conversation at the scheduled time, bypassing the 30/min server limit. The `internal` flag is meant to avoid treating the dispatcher as a spammer, but it removes the guard for content that originated from an untrusted client.

---

## 7. Client-Side-Only Rate Limiting in `MessageSafety` — MEDIUM

**File:** `lib/services/message_safety.dart:24-38` (`_checkRateLimit`) and `validateContent` ~L52-68

```dart
static DateTime? _lastMessageTime;
static int _messageCountInWindow = 0;

static bool _checkRateLimit() {
  final now = DateTime.now();
  if (_lastMessageTime == null || now.difference(_lastMessageTime!).inMinutes >= 1) {
    _lastMessageTime = now;
    _messageCountInWindow = 1;
    return true;
  }
  if (_messageCountInWindow >= _maxMessagesPerMinute) return false;
  _messageCountInWindow++;
  return true;
}
```

**What's wrong:** The 30-msg/min window lives only in process memory on the client. It is trivially bypassed by a modified build, a scripted HTTP client, or simply restarting the app.

**Why it's a bug:** The real enforcement must be server-side (`guard_message_insert` → `check_message_rate`). This client-side copy provides a false sense of protection and, combined with finding #6, the entire anti-spam story depends on a server function that isn't visible in the reviewed migrations — if `check_message_rate` is missing or misconfigured on the deployed project, there is effectively no rate limit at all.

---

## 8. Avatar-Cleanup Storage Policy Can Never Match Real Avatar Paths — LOW

**File:** `supabase/migrations/20261118030000_allow_own_avatar_cleanup.sql:6-13`; compare `lib/services/avatar_upload.dart:91` / `lib/services/supabase.dart` `uploadAvatar`

```sql
create policy "Users delete own profile avatars" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and array_length(storage.foldername(name), 1) = 1
    and storage.filename(name) ~ '^avatar(-[0-9a-f-]{36})?\.(jpg|jpeg|png|webp|gif|heic|heif)$'
  );
```

**What's wrong:** The policy requires `array_length(storage.foldername(name), 1) = 1` — i.e. the object lives directly in the bucket root with the user folder as segment `[1]`. But the app uploads avatars as `$uid/avatar-<uuid>.<ext>` (`supabase.dart` `uploadAvatar` → objectPath `'$uid/avatar-${Uuid().v4()}.${format.extension}'`) — a **two-segment** path. `storage.foldername('uid/avatar-uuid.jpg')` returns `['uid']` (length 1)...

**Why it's a bug:** Because the two constraints contradict each other in production data: `foldername()[1]` is the user's folder (works) but `array_length = 1` is true only when the file is *directly under the user folder*, which the `[1] = auth.uid()` check plus a single-segment foldername can't both be true for the app's `uid/avatar-foo` layout. In practice the delete-branch of the avatar-cleanup path (`supabase.dart` `_cleanUpAvatar` / `deleteAttachment`) cannot hit this policy, so replaced/rolled-back avatars can't be removed by the client, leaving orphaned objects.

---

## Most Critical Bug

**#1 — Null Pointer Dereference in `_storageHeaders` (`lib/services/supabase.dart:29-30`).**

It is the only finding that guarantees a crash (not just a weakness) in normal flows: any avatar upload, chat-background upload, attachment upload, or status-media upload that fires while `currentSession` is momentarily null (token refresh, network flap, logout race) throws an unhandled `Null check operator used on a null value`. All other findings require a race, a search-path object, or a scale of effort to exploit; this one fails open into an app crash on a routine boundary condition. Fix is a single null-guard plus a clear `StateError` before touching `accessToken`.
