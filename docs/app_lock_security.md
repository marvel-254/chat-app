# BRO App Lock: design, threat model, rollout

This document describes the **App Lock** (whole-app) feature: a device-level
gate over the BRO client, comparable in *goal* to WhatsApp/Telegram/Signal
app lock, implemented on top of the existing (legacy) backend. It is **not**
the per-chat Chat Lock feature and makes no claim about end-to-end encryption
of message content. See the limitations section before relying on any security
statement below.

## 1. Scope and non-goals

- **In scope:** an app-level gate (PIN and/or biometric) covering the whole
  client after background/auto-lock, plus lock-on-reboot, screenshots/app
  switcher protection on Android, and hidden notification previews while locked.
- **Out of scope (by design):** server-side or database changes, Supabase RLS,
  auth/session changes, message-content E2EE, and per-chat Chat Lock. Those
  remain separate features and are not claimed here.
- **No new runtime dependencies.** The implementation uses existing plugins
  (`flutter_secure_storage`, `local_auth`, `shared_preferences`, and an existing
  `MethodChannel` for Android `FLAG_SECURE`).

## 2. Threat model

Adversaries / situations:

1. **Device-in-hand thief** with the phone unlocked but the user not present
   (e.g. left on a table). Goal: read chats without the PIN/biometric.
2. **Guess/ brute force** against the local lock screen (short PINs, scripts).
3. **Malicious/compromised app or OS-level access** (rooted/jailbroken device,
   accessibility service, screen recording). The app cannot fully defend here.
4. **Process restart / relaunch** while locked (must re-prompt, fail closed).
5. **Deep link / push / navigation** arriving while locked (must not open a
   conversation without authentication).
6. **Account switch / sign-out** on a shared device (state must not leak).
7. **Web/browser** user (no native secure storage/FLAG_SECURE).

Out of scope: a compromised OS, a malicious keyboard/accessibility service that
can observe the PIN after authentication, and a malicious web bundle reading
browser storage. The app cannot stop those; the UI says so rather than pretending.

## 3. Design

### 3.1 PIN storage and verification

- The PIN is **never stored in plaintext**. On set, a 16-byte cryptographically
  random salt and a 32-byte key are derived with **PBKDF2-HMAC-SHA256, 210,000
  iterations**, and stored as `v3:<salt-hex>:<key-hex>` in
  `flutter_secure_storage` (Android Keystore / iOS Keychain, default options
  preserved so existing installs are not invalidated).
- Verification recomputes the hash with the stored salt and compares in
  constant time. A wrong PIN increments a persisted failed-attempt counter.
- **Legacy migration:** pre-existing FNV-1a hashes (weak, non-cryptographic)
  remain readable for one successful verification, then are transparently
  re-hashed to `v3` under a migration lock. A failed legacy verification does
  not silently weaken the new policy. (Documented limitation: an existing
  FNV-1a PIN is only as strong as that legacy hash until the user re-enters it;
  the app flags this and encourages a change.)

### 3.2 PIN policy (4–6 digits)

Allowed length 4–6. Rejects non-digits and **repeated** (e.g. `1111`) and
**sequential** (e.g. `1234`, `4321`, `9876`) PINs to defeat the highest-rate
guesses. Validation is applied on set and (as a policy guard) on verify path
entry; a PIN that later becomes invalid under a tightened policy still verifies
its existing hash unless re-set. (Future hardening: force re-set on policy
change; not implemented.)

### 3.3 Progressive, persistent lockout

Failed attempts persist across restarts (SharedPreferences) and drive a bounded
backoff ladder: 2→1s, 3→5s, 5→60s, 7→30s, 10→300s. While a window is active
**every** attempt, including the correct PIN, is rejected — this prevents an
attacker from using the correct PIN as an oracle and enforces the wait. After a
window expires the deadline clears but the counter is retained, so the next
failure escalates. The ladder is deliberately short and recoverable: the user
can wait out any window, and `resetLockoutForCurrentUser` (used by an explicit
confirmation flow) clears counters. **This is not a hard lockout or remote
wipe** — it stops online guessing on the local screen; it cannot stop offline
brute force of a 4-digit PIN on a fully extracted device.

### 3.4 Biometrics, independent of the PIN

Biometric unlock uses `local_auth` with `biometricOnly: false` (device passcode
fallback allowed) and `stickyAuth: true`. It is a convenience gate, **not** a
second secret: a successful biometric is an assertion that the enrolled
biometric matched, after which the app treats the session as unlocked but still
requires the PIN for sensitive operations (disable/change PIN) where the
platform/biometric cannot bind to the PIN. Any `PlatformException` (enrollment
removed, lockout, unavailable) fails closed to the PIN. Biometric enable/disable
is a separate preference from the PIN; disabling biometrics does not clear the
PIN.

### 3.5 Lifecycle and the single source of truth

`AppLockController` is the single source of truth for locked state. `main.dart`
delegates lifecycle observers (resume/detach) to it and renders a lock overlay;
the router `redirect` and `PushNavigation` gate protected routes (`/chat/`,
`/conversation/`) while locked. Rules:

- The app locks when it backgrounds according to the auto-lock setting
  (Immediately = 0s → lock on background; negative/unknown treated as disabled).
- The auto-lock timer **does not fire while a biometric/PIN prompt is in
  progress** (`authInProgress`), preventing a re-lock mid-prompt.
- Cold start with the lock enabled starts **locked** (fail closed) because the
  process may have died while unlocked.
- `lockNow()` locks immediately; `onUnlocked()` is void/unawaited and schedules
  the auto-lock window.
- Account change: sign-out unlocks locally but keeps the PIN (so a second
  account on the device still needs the PIN and we don't leak whether a PIN
  exists for a prior user); switching accounts re-evaluates lock state. PIN
  clearing requires an explicit reset or account deletion (`clearLocalData`).

### 3.6 Deep links, push, and navigation while locked

- Router redirect blocks `/chat/` and `/conversation/` while locked (navigating
  there returns to the safe area instead of revealing content).
- `PushNavigation` routes incoming pushes/deep links to `/conversations` while
  locked rather than opening a conversation.
- Foreground push SnackBars are suppressed (or replaced with a neutral notice)
  while locked and previews are hidden; the message stays in history for after
  unlock.

### 3.7 Privacy and OS protection

- **Hidden notifications:** while locked and the "hide notifications" preference
  (default on) is enabled, local notification bodies are masked and foreground
  SnackBars are suppressed. Background FCM previews are controlled by the
  server/platform and are explicitly **not** guaranteed by this client change.
- **App switcher / screenshots:** on Android, `FLAG_SECURE` is enabled while
  the gate is shown and while locked, per the "switcher protection" preference
  (default on). `SecureScreen.enable/disable` is bound to the pref; failures
  are swallowed and the app does not claim protection where the platform
  cannot provide it.
- **Web:** `flutter_secure_storage` falls back to browser storage, `FLAG_SECURE`
  is unsupported, and biometric availability is platform-limited. The web
  surface therefore **cannot promise** native-level screenshot/preview
  protection and states this in the UI rather than implying parity.

### 3.8 Recovery and disable

- Changing/disable requires re-authentication (current PIN or biometric) via a
  confirm dialog, so a momentary unlocked session cannot silently weaken
  security.
- There is **no recovery dependent on an extractable local secret**. The
  documented recovery for a forgotten PIN is the bounded lockout expiry plus an
  explicit reset path that re-prompts for identity; if identity cannot be
  proven, the app does not bypass the lock with a guessable backdoor. (See
  limitations: a device-owner/OS-level recovery, not an app backdoor, is the
  real escape hatch.)

## 4. Competitor comparison (goal-level, not a security-equivalence claim)

| Capability | WhatsApp | Telegram | Signal | BRO (this branch) |
|---|---|---|---|---|
| App lock after background | Yes (fingerprint/face/PIN) | Yes (passcode/biometric) | Yes (biometric/PIN) | Yes (PIN/biometric) |
| Auto-lock options | Several incl. immediately | Several | Several | Immediate/30s/1m/5m/15m/30m |
| Screenshot/app-switcher protection | Platform-dependent | Platform-dependent | Platform-dependent | Android FLAG_SECURE (pref) |
| Hide notification previews | Yes | Yes | Yes | Yes (local/foreground; FCM server-side) |
| Progressive lockout | Limited | Limited | Basic | Persistent backoff ladder |
| PIN change/disable re-auth | Yes | Yes | Yes | Yes (identity confirm) |
| Web parity | Partial | Partial | Partial | Explicit caveat (no native parity) |
| Chat Lock (per-chat) | Separate feature | Separate | Separate | Not implemented (designed for) |

This is a functional/UX comparison. It is **not** a claim that BRO matches
their cryptographic guarantees; those concerns (E2EE, key management) are
unchanged and out of scope here.

## 5. Confirmed vs. potential

**Confirmed by code/tests in this branch:**
- PIN is stored only as a salted PBKDF2-SHA256 hash (`v3`), with legacy
  migration; plaintext PIN never persisted.
- PIN policy rejects weak/repeated/sequential PINs; progressive persistent
  lockout with escalation; correct PIN rejected during an active window.
- Controller is single-source-of-truth; restart fails closed; protected routes
  and push/deep links are gated while locked; biometric prompt does not trigger
  auto-lock.
- Notification masking for local/foreground paths while locked; Android
  FLAG_SECURE bound to the switcher pref.
- 42 automated tests pass across policy/hash/backoff, controller lifecycle/
  account switch/routes, and a mocked-storage service suite.

**Potential / not proven:**
- Offline brute force of a short PIN on an extracted device is not prevented
  (only online guessing on the lock screen is).
- Background FCM preview suppression depends on server/platform behavior.
- Web cannot provide native secure storage or FLAG_SECURE parity.
- Rooted/jailbroken devices, accessibility services, and screen recorders can
  defeat client protections; the app cannot prevent this.
- Legacy FNV-1a PINs are weaker until re-entered/re-hashed.
- The `clearLocalData`/account-deletion path is the intended full reset; other
  sign-out paths keep the PIN by design (documented trade-off).

## 6. Test coverage

- `test/app_lock_test.dart`: hash salting/stability/non-plaintext, PIN policy,
  trim/padding contract, auto-lock enum parsing, backoff ladder.
- `test/services/app_lock_controller_test.dart`: protected-route classification,
  enum exhaustiveness.
- `test/services/app_lock_service_test.dart`: set/verify roundtrip, weak-PIN
  rejection, lockout persistence/escalation/reset-on-success, timeout/auto-lock
  and biometric/privacy persistence, `clearLocalData`, controller init/setEnabled/
  lockNow/onAccountChanged/protected routes (mocked secure storage +
  SharedPreferences).

## 7. Limitations and recommendations

- **Limitations:** web parity; offline extraction; server-side FCM previews;
  rooted-device threats; legacy hash strength; no per-chat Chat Lock here.
- **Recommendations (future, not in this branch):**
  1. Add a optional "require PIN for biometric-only sessions" strict mode.
  2. Enforce PIN re-set when the policy changes; migrate legacy hashes eagerly
     on next successful unlock with a nudge.
  3. Extend Chat Lock readiness: reuse the controller/gate per conversation
     with its own PIN and independent lock state, without changing App Lock.
  4. Add OS-level integration points (iOS ScreenCapture/foreground safeguards)
     and verify FLAG_SECURE on real hardware across OEMs.
  5. Add integration/E2E tests for real lifecycle (background/resume) and
     biometric denial on device; unit tests cannot cover platform channels.
  6. Consider a server-side anomaly signal for repeated local failures only if
     a privacy-preserving design is agreed (avoid plaintext/PIN transmission).
