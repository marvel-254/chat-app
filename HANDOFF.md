> **Historical handoff notes (2026-11-16/19).** Several details below predate the
> current code and deployment state. `README.md` and `docs/security-calls-push.md`
> are authoritative for setup, releases, and the nyx rollout. In particular,
> `lib/main.dart` remains ~650 lines, `lib/services/supabase.dart` remains a
> large shared service, `docs/` is intentionally retained, and the app lock now
> uses PBKDF2 in secure storage.

# BRO chat app handoff

This guide describes the app, its backend, local development, and release process. It is intended for the next developer who needs to operate or extend the current implementation.

## Architecture

- **Client:** Flutter 3.47.7. The codebase uses a screen-focused folder structure:
  - `lib/main.dart` contains `main()`, `BroApp`, routing, theme configuration, incoming-call orchestration, and update checks.
  - `lib/theme/app_colors.dart` holds all color constants and the `_P` palette.
  - `lib/screens/auth/` contains auth gate, login, and confirmation screens.
  - `lib/screens/chat/` contains the conversation list, chat screen, and all chat widgets (bubbles, composer, pickers, etc.).
  - `lib/screens/settings/` contains account settings.
  - `lib/screens/profile/` contains the user profile screen and profile-related widgets.
  - `lib/screens/navigation/` contains the navigation sidebar.
  - `lib/services/` contains domain-specific services: auth, profile, conversation, message, storage, follow, and status services, plus a thin Supabase client wrapper.
  - `lib/services/push_notifications.dart` handles Firebase Messaging registration and received notifications.
  - `lib/services/connection_monitor.dart` publishes a debounced online/offline signal from connectivity_plus.
  - `lib/ui/states.dart` holds the shared empty/error/loading/offline widgets.
  - `lib/screens/call_screen.dart` implements the call experience.
- **Authentication and data:** Supabase Auth, Postgres, and Realtime. User and conversation data are protected by row-level security and database functions/policies.
- **Object storage:** Avatars remain in Supabase Storage. Chat files and custom chat backgrounds use a private Cloudflare R2 bucket through a Cloudflare Worker. Supabase hosted Storage cannot be directly redirected to R2, so the Worker is the authenticated bridge.
- **Platforms:** Android, iOS, and Web. The repository's automated release workflow builds Android APKs; Pages builds the web app.

## User-facing features

- Register and sign in with Supabase Auth; account settings edit the username/display name, password, and avatar.
- The conversation list can suggest/search existing profiles. Conversations display profile images and usernames.
- Direct messages use Supabase Postgres and Realtime. Attachments include images, videos, and documents.
- Settings offer built-in chat backgrounds and user-uploaded images.
- See [the security, calls and push rollout guide](docs/security-calls-push.md) for the current calls lifecycle, TURN, token delivery, browser worker, setup and release gates. HTTP v1 now targets FCM registration tokens rather than old `push_tokens` FIDs.
- The Firebase project `omix-systems-cd1af` is the existing client configuration; `google-services.json` and `GoogleService-Info.plist` are public client configuration, not private keys. Confirm this project and its HTTP v1 sender credentials before deploying. iOS still needs APNs configuration. Browser and Android live delivery must be verified on staging.
- BRO production uses **`nyx`** (`dbfgyehzgrmsajpwydps`). The separate project named `bro` discussed in [#107](https://github.com/marvel-254/chat-app/issues/107) is not the production target. Historical rollout entries below do not establish which migrations are currently applied; verify against `nyx` before rollout.

## Supabase database

Migrations are in `supabase/migrations` and must be committed in timestamp order. On 2026-11-02, the three feature migrations below were applied to the linked project and `supabase migration list --linked` confirmed them as applied:

1. `20261102000000_chat_media_calls.sql` adds avatar/file buckets and access rules, call signaling policies, and the conversation-list RPC changes.
2. `20261102010000_chat_background_preference.sql` stores the selected built-in background on the profile.
3. `20261102020000_chat_background_images.sql` stores custom-background paths and secures the background bucket.

For another environment, set up the Supabase CLI and link the intended project, then review the pending migrations before applying them:

```sh
supabase migration list --linked
supabase db push --linked
```

`db push` changes the linked database. Confirm the link points to the intended project before running it.

## Cloudflare R2 storage

- **Bucket:** `chat-app-storage` (private R2 bucket).
- **Worker:** `bro-chat-storage`, currently deployed at `https://bro-chat-storage.twistedoliver211fs.workers.dev`.
- **Configuration/source:** `cloudflare/storage/wrangler.jsonc` and `cloudflare/storage/src/index.js`.
- **Worker secrets:** `SUPABASE_ANON_KEY` and `URL_SIGNING_SECRET`. They are set in Cloudflare and must never be committed or copied into this document. The Supabase anon/publishable key is used with the caller’s access token to validate the user; the signing secret protects short-lived download URLs.

Upload flow: the Flutter storage methods send the signed-in user token to the Worker. The Worker validates the token with Supabase Auth, checks conversation membership for chat files, and stores the object in R2. Background images are stored under the owner’s user ID. The Worker issues signed download links that expire after one hour. On a cache miss in R2, it falls back to a Supabase Storage signed link so files uploaded before the R2 switch remain accessible.

To redeploy the Worker after changing its source, use Wrangler from its project directory:

```sh
cd cloudflare/storage
wrangler deploy
```

To inspect buckets or the configured secret names, use `wrangler r2 bucket list` and `wrangler secret list`. These commands do not display secret values. Do not enable public access on the R2 bucket; downloads should continue through the Worker authorization flow.

## Local development

Flutter 3.47.7 is the version pinned by the GitHub workflows. On the original development machine, it is installed at `/home/marvel/flutter_sdk`; new zsh sessions include it on `PATH` through `.zprofile` and `.zshrc`. On another machine, install Flutter 3.47.7 or use the version pinned in CI.

Create a gitignored `.env.local` containing `SUPABASE_URL` and `SUPABASE_ANON_KEY`. Do not commit it. Then run:

```sh
flutter pub get
./scripts/build.sh web
# or: ./scripts/build.sh apk
```

The app defaults to the deployed Cloudflare Worker URL; a different endpoint can be supplied with `--dart-define=CLOUD_STORAGE_URL=...`. Android development also requires the Android SDK and accepted Android SDK licenses. Flutter Doctor on the original machine reported that the Android SDK is not installed there, so local Android builds need that toolchain added first.

The `lib/main.dart` file is now ~200 lines containing only `main()`, `BroApp`, routing, and theme. All screens live under `lib/screens/` and all services are split by domain under `lib/services/`. Run `flutter analyze` after any changes to verify imports are correct across the new file structure.

## GitHub builds and releases

Pushing to `main` or `master` starts three workflows:

- `.github/workflows/ci.yml`: `flutter analyze` and `flutter test`.
- `.github/workflows/build-apk.yml`: builds split release APKs and publishes a GitHub Release tagged `v<run number>`.
- `.github/workflows/pages.yml`: builds the Flutter web app and deploys it to GitHub Pages.

The signed APK workflow uses repository Actions secrets `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, and `KEY_PASSWORD`. The workflow decodes the base64 keystore and writes `key.properties` before building. The Pages workflow uses the public Supabase URL and publishable key directly because browser builds must expose client-side config; never use a service-role key there. The GitHub token needs permission to create releases; the Pages deployment also requires GitHub Pages to be enabled for the repository. Cloudflare Worker deployment is a separate Wrangler operation; the GitHub workflows do not deploy it.

**Signing note:** The release keystore (`android/app/release.keystore`) and `key.properties` are gitignored. If the keystore is ever lost or passwords forgotten, regenerate it with `keytool -genkeypair` (PKCS12 format, matching store and key passwords), base64-encode it, and update the 4 GitHub secrets. A new keystore changes the app signature — users must uninstall the old version before installing the new one.

After pushing, check the repository’s Actions page for all three runs. The release workflow should attach the three ABI APK files; the Pages workflow should finish its deployment. If a run fails, inspect the failed step’s logs before retrying.

## Operational notes

- Keep `.env.local`, Supabase credentials beyond the public app key, Cloudflare API tokens, and `URL_SIGNING_SECRET` out of Git.
- The Supabase avatar bucket is public by design; chat-file and chat-background buckets are private.
- WebRTC calls currently have no TURN relay. Configure one before relying on calls across restrictive mobile, office, or carrier networks.
- The app uses an expiring download URL, so a shared link can be opened by its holder until it expires. Keep the expiry short if the threat model changes.
- Message notification behavior is platform-specific: Android push is wired; iOS depends on APNs setup; the Flutter web client currently skips FCM until its Web Push VAPID key and service worker are configured.

## Current work status (2026-11-17)

### Fixed: App signing with release keystore (v1.3.6)

All previous APK builds (v1.2.0–v1.3.5) were **debug-signed** because the GitHub Actions workflow had no access to the release keystore. The signing configuration code existed in `build.gradle.kts` and the workflow, but the required GitHub Secrets were never set.

**Root cause of the v1.3.5 build failure:** The local keystore was PKCS12 format with different store and key passwords. PKCS12 keystores require both passwords to be identical. Android's signing tool rejected the mismatch with `KeytoolException: Given final block not properly padded`.

**What was fixed:**
- Regenerated `release.keystore` with matching store and key passwords.
- Updated `key.properties` to use the same password for both `storePassword` and `keyPassword`.
- Set up 4 GitHub repository secrets: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`.
- The v1.3.6 build succeeded — all steps passed including "Set up release keystore" and "Build APK".

**Files involved:**
- `android/app/build.gradle.kts` — signing config (unchanged, already correct).
- `android/app/key.properties` — updated `keyPassword` to match `storePassword` (gitignored).
- `android/app/release.keystore` — regenerated with matching passwords (gitignored).
- `.github/workflows/build-apk.yml` — workflow (unchanged, already reads secrets correctly).

**Important:** The keystore was regenerated, which means v1.3.6 has a **different signature** from v1.2.0–v1.3.5. Users who installed any previous version must **uninstall first** before installing v1.3.6. Future updates (v1.3.7+) will share the v1.3.6 signature and install normally.

**GitHub Secrets configured:**
| Secret | Purpose |
|--------|---------|
| `KEYSTORE_BASE64` | Base64-encoded release.keystore |
| `KEYSTORE_PASSWORD` | Keystore password |
| `KEY_ALIAS` | Key alias (`bro-release`) |
| `KEY_PASSWORD` | Key password (matches store password) |

### GitHub links removed from landing page

All links pointing to the GitHub source code repository were removed from the landing page (`web/index-landing.html`) to prevent visitors from accessing the source code.

**What was removed:**
- **"GitHub ↗"** link in the footer navigation.
- **"License"** link in the footer pointing to `https://github.com/marvel-254/chat-app/blob/main/LICENSE`.
- **"All releases ↗"** link in the download section pointing to `https://github.com/marvel-254/chat-app/releases/latest`.
- Privacy section text changed from "inspect the project on GitHub" to "Read our policies to understand how we handle your data."

**What was kept:**
- APK download links from GitHub Releases (`/releases/download/...`) — these serve the compiled APK files directly and don't expose the source code repository.
- The JavaScript that fetches the latest release from the GitHub API — it only updates download URLs and release version info, not source code access.

### Sentry error monitoring (v1.2.0+)

- **`sentry_flutter: ^9.20.0`** added to `pubspec.yaml`.
- `lib/main.dart` wraps all app initialization in `SentryFlutter.init()` with DSN pointing to `omix-systems/bro` project (DE region). `tracesSampleRate` is set to `1.0` for local/dev — consider lowering to `0.1` for production.
- `lib/widgets/sentry_test_button.dart` provides a `SentryTestButton` widget for verifying Sentry captures events during development.
- `test/sentry_test.dart` adds a widget test for the Sentry test button.
- Errors, crashes, and performance traces from user devices now flow to [Sentry dashboard](https://sentry.io/organizations/omix-systems/issues/).
- Offline caching: if the device is offline when an error occurs, Sentry queues it and sends it when connection returns.

### Fixed: BRO-4 — AlignmentDirectional null check error (v1.2.1)

- **Issue:** `TypeError: Null check operator used on a null value` at `AlignmentDirectional.resolve` in `alignment.dart`. The `Stack` widget wrapping `MaterialApp.router` in `lib/main.dart` used the default `AlignmentDirectional.topStart` alignment. During the very first frame, before `MaterialApp` provides a `Directionality` widget, `AlignmentDirectional.resolve` fails because `Directionality.maybeOf(context)` returns null.
- **Fix:** Added explicit `alignment: Alignment.topLeft` to the `Stack` widget at line 339 in `lib/main.dart`. This avoids the `AlignmentDirectional` dependency on `Directionality` context.
- **Verified:** All 20 tests pass; `flutter analyze` reports 0 errors.

### Fixed: BRO-5 — Missing database functions (v1.3.1)

- **Issue:** `PostgrestException: Could not find the function public.get_all_conversations_for_user` (29 escalating events, 2 users affected). The app calls `get_all_conversations_for_user()` via Supabase RPC, but 5 database migrations had never been pushed to the live Supabase project. The migrations also contained bugs: `converse_rows` view was referenced but never created, functions had broken SQL (cross joins with missing columns), and type mismatches (`null` without casts).
- **Root cause:** Migrations in `supabase/migrations/` were written locally but never deployed with `supabase db push --linked`. The `circles_conversations` migration referenced a non-existent `converse_rows` view and had broken function logic.
- **Fix:**
  - Created the missing `converse_rows` view in `20261114020000_circles_conversations.sql` that enriches the `conversations` table with peer identity, last message, unread count, and lock status.
  - Rewrote `get_conversations_for_user()` and `get_all_conversations_for_user()` functions with correct SQL and proper type casts (`null::uuid`, `null::text`).
  - Fixed migration order: table creation before function definitions.
  - Fixed `20261114030000_scheduled_messages.sql`: removed `now()` from partial index predicate (PostgreSQL requires IMMUTABLE functions in index predicates).
  - Pushed all 5 pending migrations to the live Supabase database.
- **Files changed:** `supabase/migrations/20261114020000_circles_conversations.sql`, `supabase/migrations/20261114030000_scheduled_messages.sql`
- **Verified:** `supabase db push --linked` succeeded; all 5 migrations applied. New v1.3.1 release built and published.

### UI Upgrades, Motion & Animations (v1.3.1)

Comprehensive end-to-end UI overhaul and motion polish across the client:
- **Motion primitives (`lib/ui/motion.dart`)**:
  - `PressScale`: interactive spring press feedback (scaling down to 0.90–0.96 with bounce back on release).
  - `FadeSlideIn`: staggered entrance animations for chat bubbles, list tiles, and dialog items.
  - `PulseScale`: gentle breathing/pulsing animation for live indicators, status rings, and unread count badges.
- **Navigation & Bottom Bar**:
  - Fixed tab index bug where `StatusScreen` highlighted Circles (index 1) instead of Status (index 2).
  - Polished `HomeNavBar` with top border gradient and rounded Volt indicator pill.
  - Polished desktop/tablet `NavSidebar` with active route highlight and profile avatar chip.
- **Conversation List**:
  - Pill search bar with glow border on focus and animated clear button.
  - "People you may know" stories carousel with glowing avatar rings and `PressScale`.
  - Staggered `FadeSlideIn` entry for conversation tiles.
  - Real-time `PulseScale` badge on unread message counts.
  - Added Floating Action Button (Volt Lime pen icon) to quickly start a new chat.
- **Chat Screen & Messaging**:
  - Outgoing bubbles with Electric Street Volt lime gradient and crisp high-contrast text.
  - Delivery receipt indicators: sending spinner, sent (`✓`), delivered/read (`✓✓`), and failed exclamation.
  - Floating "Jump to bottom" button that smoothly scales/fades in when scrolled up > 350px.
  - Composer input bar upgraded to a floating pill with spring micro-interactions.
  - AnimatedSwitcher button morphing between mic and arrow send buttons.
  - Attachment action sheet redesigned into a modern 5-category icon grid modal (Gallery, Camera, Document, GIF, Stickers).
- **Circles & Statuses**:
  - Card elevation and interactive press feedback.
  - Cohesive dark Material 3 dialogs and bottom sheets.
- **Verification**: `flutter test` passed all 20 tests; `flutter analyze` zero errors.

### Fixed: BRO-8 and BRO-9 — Circles null checks and type cast errors (v1.3.4)

Two new issues were detected by Sentry from user devices running the circles feature.

**BRO-8 — `TypeError: Null check operator used on a null value`** (54 events, escalating)

- **Cause:** `circle.description!` in `circles_screen.dart` (line 434) force-unwrapped a nullable `description` field. Although guarded by `isNotEmpty`, the `!` operator could still fire if the value changed between the guard and the use (e.g., during stream refresh). Additionally, `circles.dart` used `client.auth.currentUser!.id` in `updateCircle()`, which crashes if the user is not authenticated.
- **Fix:** Replaced `circle.description!` with `circle.description ?? ''` in `circles_screen.dart`. Replaced `currentUser!.id` with a null-safe guard in `circles.dart` that returns early if the user is not authenticated.

**BRO-9 — `TypeError: type 'CircleMember' is not a subtype of type 'Map<String, dynamic>'`** (2 events)

- **Cause:** `_MembersList` in `circle_detail_screen.dart` declared `members` as `List<dynamic>` and cast each element to `Map<String, dynamic>` using bracket notation (`member['user_id']`). However, `Circles.getCircleMembers()` returns `List<CircleMember>`, so the cast failed at runtime.
- **Fix:** Changed `_MembersList` to accept `List<CircleMember>` and use property access (`member.userId`, `member.displayName`, `member.username`, `member.isAdmin`) instead of Map bracket notation. Updated the `_members` field type in `_CircleDetailScreenState` to match.

**Files changed:** `lib/screens/circles_screen.dart`, `lib/services/circles.dart`, `lib/screens/circle_detail_screen.dart`
**Verified:** `flutter analyze` reports 0 errors.

### Landing page hero video background (2026-11-17)

Added a subtle background video to the hero section of the web landing page (`web/index-landing.html`) to give the download page a more natural, lived-in atmosphere.

**What changed:**
- **`web/assets/video/man_chatting_on_phone.mp4`** — Video file (~3.3 MB) placed in web assets for serving by the landing page.
- **`web/index-landing.html`** — Added `.hero-video-bg` wrapper with an autoplaying, muted, looping `<video>` element behind the hero content. The video uses `blur(1px)` and `saturate(0.6)` for a soft, desaturated look. A dark gradient overlay (`.hero-video-overlay`) at **40–60% opacity** keeps the hero text and CTAs fully readable while letting the video show through. The hero grid content sits at `z-index: 3` above the video layer.
- **`vercel.json`** — Added `Cache-Control: public, max-age=31536000, immutable` header for `/assets/video/*` to ensure the video is cached aggressively.
- **`scripts/vercel-build.sh`** — Rewrote the Vercel build script to be resilient: the landing page and all assets are copied to the output directory **first**, before attempting the Flutter web build. If the Flutter SDK clone or web build fails (common on Vercel due to network timeouts), the landing page still deploys with the video background. The Flutter web app (`/app/`) is now optional in the build.
- Video uses `preload="metadata"` to minimize initial load impact and `playsinline` for mobile compatibility.

**Issues resolved:**
1. **Vercel build failure:** The original build script used `set -euo pipefail` and attempted to clone the Flutter SDK before copying any files. When the clone failed (network timeout, branch not found), the entire build aborted and Vercel served the last successful deploy — which predates the video. Fixed by making the landing page the priority and the Flutter build optional.
2. **Video invisible on deploy:** The dark overlay was initially set to 85–90% opacity (`rgba(10,11,13,.85)` to `.9`), effectively a near-solid black layer that completely obscured the video behind it. Reduced to 40–60% opacity (`rgba(10,11,13,.55)` to `.4`) so the video is visible while text remains readable. Also removed the video's `opacity: 0.15` filter and reduced blur from `2px` to `1px`.

**Design rationale:** The moderate overlay opacity, slight blur, and desaturation keep the video from competing with the headline and CTA. It adds a subtle sense of motion and humanity — someone chatting on their phone — without feeling staged or distracting.

### Polished onboarding flow (v1.3.3)

The single-page onboarding screen was replaced with a **3-page swipeable onboarding flow** with animations and visual polish.

**What changed:**
- **3 onboarding pages** instead of 1 static screen:
  1. "For the people who feel like home." — conversation artwork with message tiles and voice note preview
  2. "Your circle. Your rules." — animated orbiting avatars around a central group node with connection lines
  3. "Private. Instant. Yours." — breathing shield icon with floating privacy-control badges
- **Staggered entrance animations** on each page: title fades/slides in first, then subtitle, then artwork (800ms total)
- **Ambient background glow** — a subtle radial gradient that slowly orbits behind all pages
- **Page indicators** — pill-shaped dots at the bottom that animate width on the active page
- **"Skip" button** — top-right corner lets users bypass onboarding entirely
- **Dynamic CTA button** — shows "Next →" on pages 1–2, "Get started 🚀" on page 3
- **Smooth page transitions** — 350ms `easeOutCubic` curve between pages

**Files changed:**
- `lib/screens/auth/onboarding_screen.dart` — complete rewrite (~1280 lines), added `_OnboardingPage`, `_CircleArtwork`, `_PrivacyArtwork`, `_AmbientGlowPainter`, `_OrbitAvatar`, `_CircleLinesPainter`, `_FeatureBadge`

**Verification:** `flutter analyze` 0 errors; all 20 tests pass.

### Improved auto-updater (v1.3.0)

The auto-updater in `lib/services/app_update.dart` was rewritten to provide a seamless in-app update experience for sideloaded APKs.

**Previous behavior:** Checked GitHub Releases, opened the browser to the APK download URL, and required the user to manually download and install — all outside the app. Critically, it only ran after the first frame (`addPostFrameCallback`), so if the app crashed on startup (like BRO-4), the updater never fired.

**New behavior:**

- **Direct APK download:** Downloads the APK directly to the device's app documents directory with a progress bar shown in a modal dialog.
- **Android PackageInstaller integration:** Uses a platform channel (`MethodChannel`) to `MainActivity.kt` which triggers Android's `PackageInstaller` via `Intent.ACTION_VIEW` with a `FileProvider` URI — the user sees the system install confirmation dialog without leaving the app.
- **FileProvider configuration:** `android/app/src/main/res/xml/file_paths.xml` and a `<provider>` entry in `AndroidManifest.xml` enable secure file sharing on Android 7+ (API 24+).
- **`REQUEST_INSTALL_PACKAGES` permission:** Added to `AndroidManifest.xml` to allow installing downloaded APKs.
- **Periodic background checks:** Every 6 hours the app silently checks GitHub Releases for newer versions. The check interval is stored in `SharedPreferences` so repeated launches within the window skip redundant API calls.
- **Better update dialog:** Shows release notes (truncated to 200 chars), a "Remind me later" option, and remembers which tag the user has already seen so it doesn't nag on every launch.
- **Download progress dialog:** Non-dismissible modal with `LinearProgressIndicator` showing percentage and an "Installing..." state after download completes.

**Files changed:**
- `lib/services/app_update.dart` — complete rewrite with download, progress, and background check logic.
- `lib/main.dart` — added `_startBackgroundUpdateChecks()` and `_periodicUpdateCheck()`.
- `android/app/src/main/kotlin/com/omixsystems/pulsechat/MainActivity.kt` — added `installApk` method channel handler.
- `android/app/src/main/res/xml/file_paths.xml` — new FileProvider path config.
- `android/app/src/main/AndroidManifest.xml` — added `REQUEST_INSTALL_PACKAGES` permission and `FileProvider` registration.

**Limitation:** If the app crashes before the first frame (e.g., a fatal error in `main()`), the auto-updater still cannot run. This is inherent to sideloaded APKs — there is no pre-launch update mechanism without a wrapper app or system-level installer.

## Current work status (2026-11-16)

**Refactoring at the time (historical):** UI files were split into `lib/screens/` and some services were extracted. The monolithic `lib/main.dart` and much of `lib/services/supabase.dart` are still large today, and `docs/` is intentionally retained.

### Changes
- `lib/main.dart` was partially reduced; it still contains app/router setup plus incoming-call and update orchestration.
- Screens extracted to `lib/screens/auth/`, `lib/screens/chat/`, `lib/screens/settings/`, `lib/screens/profile/`, and `lib/screens/navigation/`.
- Chat widgets extracted to `lib/screens/chat/widgets/` (bubbles, composer, pickers, etc.).
- `lib/services/supabase.dart` remains the shared Supabase facade; several domain services (reactions, read receipts, presence, calls, and others) are split out.
- Color constants moved to `lib/theme/app_colors.dart`.
- `docs/` and this handoff are retained as operational documentation.

### Completed in this session
- **Code review report:** delivered to the user; findings are listed below as outstanding issues.
- **Shared state widgets:** `lib/ui/states.dart` provides `AppEmptyState`, `AppErrorState`, `AppLoader` (with an `AppLoader.standard()` factory; call sites therefore drop `const` where a loader is used), `ListSkeleton`, and `BubbleSkeleton`. All widgets derive colors/sizes from the theme; no new dependencies.
- **Wiring in `lib/main.dart`:** the conversation list shows the loader, an error state ("Failed to load conversations"), or an empty state whose CTA refocuses the profile search; both narrow and wide chat layouts show message skeletons, a "Failed to load messages" error state, or a "Wave hello" empty state that prefills "Hey! 👋" and sends. The old inline `_EmptyState`/`_ErrorState` classes were deleted.
- **Connectivity monitoring:** `connectivity_plus: ^7.3.2` added to `pubspec.yaml`; `lib/services/connection_monitor.dart` watches the connectivity stream with a 3-second debounce and exposes a static `isOnline` notifier. `ConnectionMonitor.start()` is called on app start and disposed on shutdown; `OfflineBanner` (in `lib/ui/states.dart`) renders as a non-tappable overlay at the top of the screen when offline. The app initializes connection monitoring before the Supabase auth stream so a reload while offline is handled gracefully.
- **Verification:** `flutter analyze` reports no issues; all three widget tests pass.
- **Deferred by decision:** offline *queued sends* (compose offline → queue → auto-flush on reconnect) are part of Phase B1, not this workstream; they require `PendingMessage`.

Uncommitted work in progress: a code review was completed against these changes, and the shared-state and connectivity workstreams from the follow-up plan are implemented and verified.

### Completed in this session

- **Code review report:** delivered to the user; findings are listed below as outstanding issues.
- **Shared state widgets:** `lib/ui/states.dart` provides `AppEmptyState`, `AppErrorState`, `AppLoader` (with an `AppLoader.standard()` factory; call sites therefore drop `const` where a loader is used), `ListSkeleton`, and `BubbleSkeleton`. All widgets derive colors/sizes from the theme; no new dependencies.
- **Wiring in `lib/main.dart`:** the conversation list shows the loader, an error state ("Failed to load conversations"), or an empty state whose CTA refocuses the profile search; both narrow and wide chat layouts show message skeletons, a "Failed to load messages" error state, or a "Wave hello" empty state that prefills "Hey! 👋" and sends. The old inline `_EmptyState`/`_ErrorState` classes were deleted.
- **Connectivity monitoring:** `connectivity_plus: ^7.3.2` added to `pubspec.yaml`; `lib/services/connection_monitor.dart` watches the connectivity stream with a 3-second debounce and exposes a static `isOnline` notifier. `ConnectionMonitor.start()` is called on app start and disposed on shutdown; `OfflineBanner` (in `lib/ui/states.dart`) renders as a non-tappable overlay at the top of the screen when offline. The app initializes connection monitoring before the Supabase auth stream so a reload while offline is handled gracefully.
- **Verification:** `flutter analyze` reports no issues; all three widget tests pass.
- **Deferred by decision:** offline *queued sends* (compose offline → queue → auto-flush on reconnect) are part of Phase B1, not this workstream; they require `PendingMessage`.

### Outstanding review findings

Blocking:

1. The `conversations` table has no UPDATE RLS policy, so `Supa.setMessageExpiry` and `Supa.getOrCreateDm` writes silently no-op. Fix with a narrow UPDATE policy or a SECURITY DEFINER function.
2. "Pin message" is offered on peer messages (client-side), but the "Sender updates own message" policy plus the `guard_message_update` trigger reject non-author updates. Gate the client action per-message, or add a SECURITY DEFINER `pin_message()` function (keeping the 5-pin limit).
3. `Supa.updateProfileDetails` unconditionally writes `default_message_expiry`, so a null value overwrites the stored default with `'0 seconds'`. Make the update map conditional.

Non-blocking:

4. `delete_expired_messages()` is never scheduled; `pg_cron` is not in any migration.
5. Privacy columns (`photo_visibility`, `status_visibility`, `about_visibility`) are stored but not enforced in `get_conversations_for_user`, `getProfile`, or `record_last_seen`.
6. The pin call site omits `conversationId`, so the client-side 5-pin guard is skipped.
7. `last_seen` is recorded on app resume only, not on cold start.
8. Minor: `watchMessages` re-queries `message_reads` per snapshot via asyncMap; follower counts load all follows instead of using `.count()`; there is no settings UI for `read_receipts_enabled`/`default_message_expiry`; `expires_at` is set with the client clock (skew risk).

### Remaining plan

**Phase B — core chat polish:**

- `lib/models/pending_message.dart`: `localId`, `status` (`sending`/`sent`/`failed`/`queued`), `toOptimisticMessage()`, retry count.
- `lib/chat/widgets.dart`: `UnreadDivider`, `JumpToBottomButton`, `PendingBubble` (tap-to-retry), `TypingFooterRow`, `FileBubble` (non-image attachments; note the no-comments repo rule applies to all new code except `///` dartdoc on public widgets).
- `lib/main.dart`: optimistic append in `_send`/`_sendAttachment` with matching by `localId`; unread divider plus jump-to-bottom button when scrolled >400px; typing footer stub.
- Phase B1: offline queued sends — queue failed/offline sends, auto-flush on reconnect using `ConnectionMonitor.isOnline`.
- Deferred to Phase C: reply-to, reactions, in-conversation search.

**Phase C — social surfaces:**

- Statuses screen (sidebar entry, story viewer, ring avatars, create flow) using `Supa.createStatus`/`Supa.watchStatuses`.
- Follow UI using `isFollowing`/`setFollowing` and the follower-count RPC.
- Settings toggles for read receipts and default message expiry.

### Handoff mechanics

- Local SDK: `/home/marvel/flutter_sdk/bin/flutter`; run analyze/test from the repo root.
- All work so far is uncommitted; review findings plus the remaining phases describe exactly where to resume.

## Current work status (2026-11-19)

### Fixed: custom chat background upload and all profile writes (commit 7897e72)

**Symptom:** every custom chat background image upload appeared to fail with "We need a JPEG, PNG, WebP, or GIF under 10 MB". Verified in Chromium via agent-browser against a local `flutter build web` with the real Supabase config.

**Root cause:** the image upload itself succeeded (R2 `/upload/background` 200, `/sign` 200), but the follow-up `PATCH /profiles` returned 42501 `permission denied for table profiles`. Migration `20261106000000_privacy_and_fixes.sql` revoked SELECT on `public.profiles`; PostgreSQL still needs SELECT on the `id` column read by `UPDATE ... WHERE id = ...` and by the RLS policy. Every profile write (avatar, display name, read receipts, background) was broken, not just backgrounds. Direct reads of `profiles.avatar_url` and `profiles.read_receipts_enabled` were rejected for the same reason.

**Fix:** migration `20261119200000_restore_profile_write_privilege.sql` grants `SELECT (id)` only, keeping masked columns behind `visible_profiles`. Client reads in `lib/services/supabase.dart` and `lib/services/read_receipts.dart` now use `visible_profiles`. Migration pushed to the linked project; CI and Pages green on commit 7897e72.

**Verified:** upload 200, sign 200, profile PATCH 204, preview download 200, tile shows "My image" and is selected; `flutter analyze --no-fatal-warnings --no-fatal-infos` has no errors; all 82 tests pass.

### Open-issue triage correction

Several items previously listed as outstanding are already resolved in the current tree: the `conversations` UPDATE policy exists, `updateProfileDetails` now writes `default_message_expiry` conditionally, `delete_expired_messages` is scheduled via `cron.job`, voice notes are implemented in `lib/services/voice_note.dart`, and profile-picture reads now use `visible_profiles`. Still open: `Supa.setMessagePinned` accepts `conversationId` but does not pass it to the `pin_message` RPC, so the client-side five-pin guard is skipped; the pin menu is also offered on peer messages that the database trigger rejects.

### Polished: pin-message guard (2026-11-19)

The previously reported pin issues were already resolved server-side and in the UI: `_showMessageActions` only offers Pin on the author's messages, and `public.pin_message(msg_id, do_pin)` verifies authentication, conversation membership, author ownership, and the five-pin limit using the conversation derived from the message row. Removed the unused `conversationId` parameter from `Supa.setMessagePinned` and its call site so callers no longer assume a client-side guard exists. Analyzer clean of errors, 82 tests pass.

## Current work status (2026-12-05)

### Wave 1 (2026-12-05) — 11 issues closed
- **#218–221** Onboarding & landing: explicit account actions, desktop width constraint, desktop empty pane discovery actions, web-app-first landing page (4 files).
- **#184–185, #192** Crash-safety: missing profile renders not-found state; follow lists show error/retry; notification settings show loading state (profile/followers/notification screens).
- **#216, #209, #217, #214, #206** Bestie UX: starter prompts, history retry, provider disclosure, quota display, copy/share actions (ai_chat files).

### Wave 2 (2026-12-05) — 8 issues closed
- **#222–224** Navigation: Android system Back returns to conversations; deep links preserved through sign-in; landing page APK links updated to v1.6.5.
- **#178, #177, #174** Status: accessible/motion-aware viewer (pause/resume, reduced-motion, image description), creator insights screen, lightweight reactions (6 emojis, upsert/remove, insights breakdown). Added migration `20261216000000_status_reactions.sql` for `status_reactions` table + `image_description` column on `statuses`.
- **#187–188** Music: playlist rename/delete/reorder (owner-scoped DB ops), library client-side search/filter/sort/pagination (no backend RPC needed). New tests for both.

### Critical fixes & safeguards
- **`createStatus` resilience**: fallback retry without `image_description` if column absent (prevents status posting breakage before migration deploys).
- **`followers_following_screen.dart`**: error/retry states instead of false empty lists (addresses #185).
- **Analyzer clean**: removed inline comments, fixed `deprecated_member_use` → `initialValue`, eliminated trailing whitespace.
- **Supabase migration** `20261216000000_status_reactions.sql` adds `status_reactions` table with RLS and realtime publication; `image_description` column on `statuses`.

### Verification
- `flutter analyze`: **No issues found**
- `flutter test`: **257 tests passed** (includes new tests for status viewer, insights, music pagination, playlist ops)
- `./scripts/build.sh web`: **Success**
- CI Checks (analyze, test, web, android), CodeQL, Pages, Supabase CI/CD: **All green**

### Open issues (52 remaining)
Priority areas:
- **Calls P1/P2**: #179 (callee missing initial WebRTC offer), #180 (incoming call outside foreground), #186 (TURN/ICE failures).
- **Bestie remaining**: #198 (protect unsaved), #199 (retry/regenerate), #200 (streaming), #201 (Markdown), #202–#215 (memory, model selection, multimodal, search/pagination, renaming, feedback, web search, edit resend).
- **Friendship/timeline**: #181 (owner-stamped RPCs), #182 (date visibility), #183 (follow privacy).
- **Circles/communities**: #154–167 (staged roadmap, ownership atomicity, safe joining, channels, moderation, events, threads, roles, search).

### Handoff mechanics (unchanged)
- Local SDK: `/home/marvel/flutter_sdk/bin/flutter`; run analyze/test from repo root.
- Supabase project: **nyx** (`dbfgyehzgrmsajpwydps`). Production DB deploy gated by `SUPABASE_PRODUCTION_DEPLOY_ENABLED` (currently unset → migration in repo but not applied). **This means #174/#177/#178 are closed on the client side but their backend tables/columns are NOT live in production.** Reactions will show error snackbar; `createStatus` has a fallback so posting still works.
- Cloudflare Worker `bro-chat-storage` at `twistedoliver211fs.workers.dev`.
- Flutter 3.47.7 pinned at `/home/marvel/flutter_sdk`.

### Operational risks & lessons (Dec 5 session)

1. **Multi-agent single-tree is unsafe.** Three pi agents ran in the same checkout. One agent ran `git checkout` on "unintended files" to undo its own exploratory edits, which silently destroyed another agent's committed-to-tree work. Recovery required replaying `edit` tool calls from the pi session JSONL (`/home/marvel/.pi/agent/sessions/...`). Next time: use `herdr worktree` for isolated agent trees, or enforce `git checkout`/`stash`/`reset` bans in agent prompts and monitor.

2. **Ownership labels didn't prevent cross-contamination.** Even with explicit file lists, Bestie agent patched `supabase.dart` to fix its own type errors; status agent added a route in `lib/main.dart`. Both were outside their declared ownership. The review step caught it, but it's a recurring pattern — agents don't self-enforce boundaries.

3. **Issues closed ≠ features shipped.** #174/#177/#178 are closed on GitHub and the client code is in `main`, but the Supabase migration (`20261216000000_status_reactions.sql`) is NOT deployed to production (deploy gate disabled). The `status_reactions` table and `image_description` column do not exist in nyx. Client code has a fallback (`createStatus` retries without `image_description`) so status posting doesn't crash, but reactions will error and insights will show empty data until the migration is applied. **Do not close issues that depend on schema changes until the deploy gate passes.**

4. **Recovery from pi session logs is a last resort, not a process.** The ability to replay `edit` calls from the JSONL saved the wave 1 work, but it's manual, fragile, and depends on the agent's internal logging format staying stable. Don't build a workflow around it.

5. **Supabase deploy gate is silent when disabled.** The `supabase.yml` deploy job just skips with no error. Add a CI step that fails (or at minimum warns loudly) if a migration was added but `SUPABASE_PRODUCTION_DEPLOY_ENABLED` is false.

Next session recommendation: use `herdr worktree` for parallel agents, enforce git-safety via tool restrictions, and add a pre-close check for DB deploy status.

---

## 2026-12-23 — Apps & Bots platform (#240–242, one PR) — IN PROGRESS

Worktree `.worktrees/apps-bots-240-242` on branch `feat/apps-bots-240-242` (base `fc52a5e`). Issues #240 (HTML5 game hosting + WebView runner), #241 (turn-based 2-player game sessions + chat cards), #242 (Internet Archive streaming + watch party) — all "Apps & Bots" enhancements under #231.

**Backend (migration `supabase/migrations/20261223000000_apps_bots.sql`, reviewed, NOT applied to prod — no DB password available):**
- Extends `messages.content_format` CHECK with `game_challenge_v1`/`watch_party_v1` and replaces the `bro_require_signal_message` trigger so those two plaintext JSON card formats are allowed (they carry only a session id + public media metadata, no private content).
- New tables `public.game_sessions` (turn-based 2-player) + `public.watch_sessions` (sync playback), RLS enabled with **member SELECT policies** (`is_conversation_member`) so Realtime works; **no direct INSERT/UPDATE policies** — all writes via SECURITY DEFINER RPCs (`create/join/submit/finish/get_game_session`, `create_watch/set_watch_playback/get_watch_session`), each checking `is_conversation_member`. `create_*` return the full session row (fixed to match the Dart models); `join/submit/finish/get/set_watch/get` already did.
- Constraint: polls precedent — no recursive policies; helpers use the existing non-recursive `public.is_conversation_member(uuid)`.

**Client (new, all under `lib/`):**
- `models/mini_app.dart` — `GameSession`, `WatchSession`, `GameChallengeContent`/`WatchPartyContent` (parse), `MiniApp` catalog (SnakeIt/BrickIt/HexGL + Watch Party), `gameTitleFor`. 14 unit tests pass.
- `services/legacy_message_codec.dart` — added `gameChallenge`/`watchParty` format constants.
- `services/supabase.dart` — MiniApps RPC section (create/join/submit/finish/get game; create/set/get watch) + preview labels in `displayContent`. `_miniRequireMap` helper.
- `services/archive_catalog.dart` — Internet Archive Advanced Search + metadata → direct MP4 + thumbnail (`search`, `resolve`).
- `screens/chat/mini_app_cards.dart` — `GameChallengeCard`/`WatchPartyCard` (RPC load + Realtime on the session table, client-side id filter) + `showAppsBotsHub` (games + watch-party movie picker via ArchiveCatalog) + `_MoviePickerSheet`.
- `screens/chat/mini_app_sheet.dart` — `GameSessionSheet` (turn logic: waiting/join/play/submit-turn/rematch/result) + `WatchSessionSheet` (resolve media, host play/pause sync via `setWatchPlayback`). `kMiniAppBaseUrl` (override `--dart-define=MINI_APP_BASE_URL`).
- `screens/chat/mini_app_player_mobile.dart` (webview_flutter, polls `window.BroAppResult`) and `mini_app_player_web.dart` (inline iframe + score field) with a conditional import so the **web build stays clean** (webview_flutter is mobile-only).
- `chat_screen.dart` — "Apps & Bots" action-bar item (opens hub) + content-dispatch cases rendering the cards; helper `_miniAppContentOrText`.
- `assets/games/{snakeit,brickit,hexgl}/index.html` — demo games that set `window.BroAppResult` on finish. `pubspec.yaml`: `webview_flutter ^4.10.0` + `assets/games/`.
- `test/mini_app_models_test.dart` — 14 tests (sessions round-trip/helpers, content parsing incl. wrong-format/bad-JSON, catalog, ArchiveMedia).

**Status:** `flutter analyze` 0 errors; mini_app models test 14/14. Web build running (background). Not committed/pushed/PR yet. Migration NOT applied to prod (no Supabase DB password available — apply via CI/deploy or restore the credential).

**Deployment notes / refinements:** games load from `assets/games/` on web and from `MINI_APP_BASE_URL/<game>/index.html` on mobile (host the HTML5 games there). Native WebView runner is the #240 piece on mobile; web uses an iframe. Synchronized-playback precision (drifting video clocks) is the next refinement — currently host sets session state via `setWatchPlayback`. Internet Archive search uses the public Advanced Search API (no credentials).

**PR #296** opened (feat/apps-bots-240-242 → main), commit `295c443` (rebased, pushed as `0196b31`). Migration NOT applied to prod (no DB credential) — needs the normal deploy/CI path. Full suite 318 pass + 1 pre-existing failure (sentry_fixes_test). analyze 0 errors, web build OK.
