# BRO Production-Grade App Updater — Audit & Implementation Plan

Branch: `feat/app-updater-audit` (worktree `/tmp/opencode/bro-updater`)
Base: `origin/main` @ `bd06926` (matches the rebase target; the in-progress rebase
of 12 perf/presence/chat commits on `main` does not touch update files).

> Note on repo state: `main` is currently mid-rebase (`git rebase` in progress,
> clean tree, no conflicts, 12 commits remaining). This worktree was created from
> `origin/main` so the in-progress rebase is never disturbed. If the rebase later
> modifies the files here, rebase this branch onto the completed `main`.

---

## PHASE 1 — REPOSITORY AUDIT

### Files inspected
- `lib/services/app_update.dart`
- `lib/main.dart` (startup + background timer wiring, lines ~477–511)
- `lib/screens/settings/about_app_screen.dart` (manual "Check for updates" → `checkNow`)
- `android/app/src/main/kotlin/.../MainActivity.kt`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/res/xml/file_paths.xml`
- `test/app_update_abi_test.dart`, `test/app_update_test.dart`
- `.github/workflows/build-apk.yml`, `release.yml`, `ci.yml`
- `scripts/verify_apk_signing.sh`, `scripts/build.sh`
- `web/release.json`, `web/service-worker.js`

### 1.1 Existing functionality (confirmed)
- Startup calls `AppUpdate.promptIfNeeded(context:, currentVersion:)` after a 2s
  delay (`main.dart:482`) — **this performs a synchronous GitHub release lookup
  on every launch**, bypassing the 6-hour throttle.
- A `Timer.periodic(AppUpdate.checkInterval)` runs every 6h and calls
  `backgroundCheck`, which *does* respect `_shouldCheck()`.
- `checkNow` (Settings) bypasses throttling and calls `latestNewerThan` directly.
- Release fetched from `GET /repos/{repo}/releases/latest` (not `/releases`), so
  prereleases are **not** filtered server-side but `/releases/latest` excludes
  drafts/prereleases by GitHub semantics.
- APK selected by `selectApkAsset` (ABI → universal → first APK).
- Download via `http.Request` + `Range: bytes=N-` into `.part`, then SHA-256 +
  ZIP header verify, then rename to `bro_update.apk`, then native
  `verifyApkSignature` and `installApk`.
- Native: FileProvider URI (SDK≥23) or `file://` (older), `REQUEST_INSTALL_PACKAGES`
  permission declared, `canRequestPackageInstalls` gate.

### 1.2 Confirmed defects
1. **Startup bypass (P1, spec Phase 2):** `promptIfNeeded` always calls
   `latestNewerThan` on launch → GitHub API hit every app open, ignores the
   6h throttle. This is the headline defect.
2. **No explicit result states:** every failure (`timeout`, `SocketException`,
   malformed JSON, 403 rate limit, 404) collapses to `null`, indistinguishable
   from "up to date". Settings shows "BRO is up to date" when it actually
   couldn't check. (spec Phase 2/8)
3. **No ETag / conditional requests:** every check downloads the full release
   JSON body (small, but no `If-None-Match`/304 optimization).
4. **No request deduplication:** overlapping startup + timer + manual checks can
   fire concurrent GitHub calls.
5. **Rate-limit handling absent:** GitHub 403/429 with `Retry-After` is treated
   as a generic error/offline; no backoff; repeated manual checks can trip the
   60/hr unauthenticated limit.
6. **Resume is buggy:** on a resumed download the code re-reads the entire
   `.part` into a SHA256 and also re-verifies the ZIP header from the *partial*
   file (`_readHeader(part)` reads first 4 bytes — OK, but the digest loop
   re-hashes the whole partial, then appends; if the server returns 200 instead
   of 206 it deletes the partial but the digest/append logic assumes
   `append == (206 && existing>0)` — however when 200 is returned it writes from
   0 but `downloaded` starts at `start` (the old partial size), producing a
   **wrong progress counter** and a potential corrupted file if the old partial
   wasn't deleted before the append-mode sink was opened). Actually the code
   deletes the part when `!append`, so it is safe for correctness but the
   progress total (`start + contentLength`) is wrong when 200 (server ignored
   Range and sent full body) — progress can exceed 100% briefly.
7. **No `Content-Range` validation:** accepts any 206 and appends, even if the
   server's range doesn't match the requested offset → corrupted partial.
8. **416 handling:** deletes partial and fails with a generic message; no clean
   restart-from-zero path surfaced to the user.
9. **No max size / disk-space pre-check:** unbounded download; no check for
   insufficient storage; no cap.
10. **`verifySha256` silently accepts missing digest** (`return null` when no
    `sha256:` prefix / wrong length). Spec Phase 6 requires *rejecting* missing
    digests for stable official releases. Currently a release without a digest
    would install after only a ZIP-header check.
11. **No download abort/cancel UX:** dialog is non-dismissible during download;
    no retry inside the dialog; a transient network error leaves the user with
    only "Close".
12. **Installation completion not verified:** `installApk` returns `true` as soon
    as the install intent is *launched* (not user-confirmed). `promptIfNeeded`
    marks the tag seen after `downloadAndInstall` returns non-null, i.e. after
    the installer opened — **not** after the new version is actually installed.
    Pending state is not persisted, so on next launch the app re-prompts (or,
    if `_seenKey` was set, never detects the pending/completed state).
13. **`resolveDeviceAbi` fallback to `arm64-v8a`** for any unrecognized ABI and
    silently returns a universal/first APK when ABI mismatched — spec requires
    never silently picking an incompatible APK and giving a clear recovery.
14. **`selectApkAsset` universal detection** treats any name without
    `arm64-v8a|armeabi-v7a|x86_64|-arm64|-x86` as universal — fragile: an
    `arm64` (not `arm64-v8a`) or `x86` (not `x86_64`) name is misclassified.
15. **No ETag/304 caching of the release metadata** (only a last-check timestamp).

### 1.3 Security weaknesses
- **Missing-digest acceptance (critical):** stable release with no/malformed
  digest installs after ZIP-header check only (defect 10).
- **TLS: `SecurityContext(withTrustedRoots: false)` + two hardcoded Sectigo root
  PEMs for `api.github.com` only.** The *download* path (`http.Client`) uses
  default trusted roots (OK), but the hardcoded pin is narrow and brittle —
  if GitHub rotates to a different CA chain, checks fail (fail-closed, acceptable
  but must be documented). Download hosts are not cert-pinned (acceptable; do
  not add pinning without rotation strategy — spec).
- **Redirect host validation** exists for downloads (`_isTrustedDownloadHost`
  after following), but only checks the *final* URL host against a set that
  includes `github.com`/`api.github.com`/`*.github.com`/`*.githubusercontent.com`
  — reasonable. However `_maxRedirectHosts` naming is misleading (it also
  drives download trust). Redirect *to* a `http://` downgrade is blocked by the
  scheme check. Good baseline.
- **`GITHUB_TOKEN` from `Platform.environment`** on Android — env vars are not
  normally present in Flutter apps; harmless but the token would ship if injected.
  Prefer not embedding tokens in client builds.
- **Signature verification compares SHA-256 of signer cert sets** — good, but
  no explicit **signing-key lineage / rotation** policy (spec Phase 6). It
  rejects any mismatch (fail-closed) which is correct; rotation needs a documented
  trusted-old-cert exception.
- **`installApk`** does not verify the APK is within the FileProvider-granted
  path beyond `FileProvider.getUriForFile` (throws if outside paths → caught as
  generic error). OK.

### 1.4 Performance bottlenecks
- Full release JSON on every launch (no 304).
- No dedup → N concurrent checks on startup if timer/startup overlap.
- Resume re-hashes the entire partial before appending (wasteful O(n) per retry;
  acceptable but can be optimized by streaming+hashing the partial once and
  caching, or by trusting Range+Content-Range and hashing incrementally).
- Background check runs on the isolate/UI path (`_backgroundUpdateCheck` awaited
  in timer callback; fine but should not block UI).

### 1.5 Missing tests
- Version edge cases: leading `v`, build metadata `+build`, prerelease
  (`1.5.0-beta`), 2-component, whitespace, non-numeric.
- `selectApkAsset`: `arm64` vs `arm64-v8a`, `x86` vs `x86_64`, universal naming,
  ambiguous duplicates (two `arm64-v8a`), malformed names, non-APK assets,
  missing digest, digest format.
- Download resume: mocked HTTP 206 + `Content-Range`, 200-during-resume, 416,
  partial corruption detection, progress correctness, size cap.
- Check states: `updateAvailable/upToDate/offline/rateLimited/error`, throttling
  (6h), forced manual check, dedup (single in-flight), ETag 304, Retry-After.
- SHA-256: missing digest (should reject in stable), malformed digest, correct,
  incorrect.
- `parseVersion`/`isNewer` prerelease handling.

### 1.6 Backward-compatibility risks
- Renaming `AppUpdateInfo` fields or changing `promptIfNeeded`/`checkNow`
  signatures breaks callers (`main.dart`, `about_app_screen.dart`). Keep them
  working; add new APIs alongside.
- Changing the download temp filename/path could orphan existing `.part`
  files — support migration/cleanup of the old `bro_update.apk.part`.
- Changing release asset selection must still find the existing
  `app-<abi>-release.apk` names used by `release.yml` and present in
  `web/release.json`.
- Web/PWA must remain untouched (separate path).

---

## IMPLEMENTATION PLAN (phases 2–11)

All work isolated in this worktree/branch. Tests are hermetic (injected
`http.Client` mocks, no network). No local Gradle/Android builds (limited
resources); `flutter analyze` + `flutter test` are the gates.

- **Phase 2:** New `UpdateCheckCoordinator` + `UpdateCheckResult` sealed types
  (`updateAvailable/upToDate/offline/rateLimited/error`). Injectable client,
  ETag cache in prefs, 6h default throttle, forced/manual bypass, in-flight
  dedup, `Retry-After`, timeouts. Keep `AppUpdate.checkInterval`,
  `latestNewerThan`, `promptIfNeeded`, `checkNow` behavior-compatible (add,
  don't break).
- **Phase 3:** Strict semver (prerelease rejected for stable), release metadata
  validation, duplicate/ambiguous asset rejection, tag↔pubspec agreement check
  (workflow-side), digest required for stable.
- **Phase 4:** Rework `selectApkAsset` with explicit ABI/universal/ambiguous
  classification; clear "no compatible APK" result.
- **Phase 5:** Deterministic temp lifecycle; Range/206/`Content-Range` validation;
  200-during-resume restarts cleanly; 416 restart; size cap + storage check;
  progress accuracy; cleanup of stale `.part`/expired files.
- **Phase 6:** Require+validate SHA-256 for stable (reject missing/malformed);
  keep signature check independent; HTTPS + trusted host + redirect validation
  (keep, document pinning).
- **Phase 7:** Native: persist pending update (version + APK path/hash) before
  launching installer; on next launch compare installed version vs pending and
  report completed/failed; permission recovery channel + message. Do NOT claim
  installed on intent launch.
- **Phase 8:** Upgrade `UpdateProgressDialog` with states (available/downloading/
  verifying/installing/completed/failure), speed/size, retry, permission help,
  theme-aware, accessible.
- **Phase 9:** Harden `build-apk.yml`/document `release.yml` as the publisher:
  signing verify (exists), checksums (exists), version metadata validation,
  reject unsigned/malformed, prevent duplicate assets. Keep asset naming.
- **Phase 10:** No changes to `web/release.json`/`service-worker.js` behavior;
  verify web path unaffected.
- **Phase 11:** Expanded unit tests per the list; `flutter analyze` + `flutter test`.

### Constraints honored
- Do not rebuild from scratch; preserve working behavior.
- No new distribution platform; GitHub Releases only.
- No background-download dependency.
- No certificate pinning added without rotation strategy (keep existing,
  document it).
- No local Android/Gradle builds; analyze + test only.