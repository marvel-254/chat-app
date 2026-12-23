# BRO application

[![CI Checks](https://github.com/marvel-254/chat-app/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/marvel-254/chat-app/actions/workflows/ci.yml)
[![Release](https://github.com/marvel-254/chat-app/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/marvel-254/chat-app/actions/workflows/release.yml)
[![Supabase CI/CD](https://github.com/marvel-254/chat-app/actions/workflows/supabase.yml/badge.svg?branch=main)](https://github.com/marvel-254/chat-app/actions/workflows/supabase.yml)
[![Deploy to GitHub Pages](https://github.com/marvel-254/chat-app/actions/workflows/pages.yml/badge.svg?branch=main)](https://github.com/marvel-254/chat-app/actions/workflows/pages.yml)
[![Latest release](https://img.shields.io/github/v/release/marvel-254/chat-app?label=release&sort=semver)](https://github.com/marvel-254/chat-app/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.7-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Platforms](https://img.shields.io/badge/platforms-Android%20%7C%20Web-3DDC84?logo=android&logoColor=white)](#installation)
[![License: Proprietary](https://img.shields.io/badge/license-proprietary-red.svg)](LICENSE)

[BRO](https://bro.omixsystems.store) is a dark-mode, Flutter-based messaging app for Android and the web, with real-time chat, voice and video calls, Status, Circles, Posts, custom chat backgrounds and in-app updates.

The client lives in this repository and talks to a Supabase backend (Auth, Postgres, Realtime, Edge Functions), with optional Cloudflare R2 storage and relayed WebRTC calls. Architecture, storage flow, migrations, local setup and release operations are documented in [HANDOFF.md](HANDOFF.md) and the guides under [Important Links](#important-links).

***

**NOTICE: BRO chat messages are not end-to-end encrypted.** New text is stored as plaintext and is readable by the service operator. Do not use BRO for content that requires end-to-end confidentiality. See the [security, calls and push rollout guide](docs/security-calls-push.md) for the threat model, calls, TURN, push, deployment and validation details.

***

## Contents

- [BRO App and Features](#bro-app-and-features)
- [Installation](#installation)
- [Uninstallation](#uninstallation)
- [Important Links](#important-links)
- [Debugging](#debugging)
- [For Maintainers and Contributors](#for-maintainers-and-contributors)
- [Forking](#forking)
- [Credits and Acknowledgements](#credits-and-acknowledgements)
- [License](#license)

---

## BRO App and Features

BRO is one Flutter client. The maintained targets are **Android** (API 23 / Android 6.0 or newer) and **Web** (a static landing page plus the Flutter PWA under `/app/`). Folders for iOS, macOS, Linux and Windows exist in the tree, but they are not part of the release automation.

- **Chat** — direct messages in real time over Supabase Postgres and Realtime; images, videos, documents and voice notes; reactions, replies, read receipts, pinning, scheduled messages, message expiry, search, and built-in or uploaded chat backgrounds.
- **Calls** — WebRTC audio and video calls with server-authoritative call sessions, Recent Calls history, camera switching, and an optional Cloudflare Realtime TURN or coturn relay.
- **Status** — share status updates with a viewer, reactions, insights and image descriptions.
- **Circles and Groups** — group conversations, membership and admin roles, invites, and circle-scoped conversations.
- **Posts** — social posts with drafts, reactions, notifications and shareable deep links.
- **Notifications** — Firebase Cloud Messaging HTTP v1 on Android and Web Push in browsers, with per-account notification preferences.
- **Privacy and account controls** — app lock with device credentials/biometrics and PBKDF2-protected local storage, linked devices, close friends, block/report, profile visibility settings and account deletion.
- **In-app updates** — Android releases check GitHub Releases in the background and install signed APK updates directly.

---

## Installation

BRO releases use `CORE+BUILD` versions such as `v1.9.2+2137`. `CORE` is `major.minor.patch` and is what the in-app updater compares; `BUILD` is a monotonic counter used as the Android `versionCode`. The latest version is shown by the release badge above and on [GitHub Releases](https://github.com/marvel-254/chat-app/releases). As of this writing the latest release is [`v1.9.2+2137`](https://github.com/marvel-254/chat-app/releases/tag/v1.9.2%2B2137).

**NOTICE: Install BRO only from the official [GitHub Releases](https://github.com/marvel-254/chat-app/releases) or the official website links in this README.** APKs from other sources cannot be verified and should not be trusted. A build signed with a different key cannot be installed over an existing app even if its version is newer.

BRO supports Android 6.0 (API 23) and newer. Releases provide split-per-ABI APKs; choose the one that matches your device:

- `app-arm64-v8a-release.apk` — 64-bit ARM devices (most modern phones)
- `app-armeabi-v7a-release.apk` — 32-bit ARM devices
- `app-x86_64-release.apk` — x86_64 devices and emulators
- `checksums.txt` — SHA-256 digests for each APK

### GitHub Releases

Android releases are published on [GitHub Releases](https://github.com/marvel-254/chat-app/releases). Every push to `main` runs the [`release.yml`](.github/workflows/release.yml) workflow, which computes the next `CORE+BUILD` version, builds release-signed split APKs, verifies the signing certificate fingerprint against `RELEASE_CERT_FINGERPRINT`, generates `checksums.txt`, tags the commit and publishes the release. The APKs are listed under the **Assets** dropdown of each release.

Direct download of the recommended build: [`app-arm64-v8a-release.apk`](https://github.com/marvel-254/chat-app/releases/latest/download/app-arm64-v8a-release.apk).

When sideloading, allow installation from unknown sources for your browser or file manager when Android prompts you. You can also install with `adb`:

```sh
adb install -r app-arm64-v8a-release.apk
```

The manual [`build-apk.yml`](.github/workflows/build-apk.yml) workflow is kept only as a smoke build and does not create releases.

### Web App

No installation is required for the browser build:

- **Production (Vercel):** [https://bro.omixsystems.store/](https://bro.omixsystems.store/) — landing page, with the Flutter web app mounted at [https://bro.omixsystems.store/app/](https://bro.omixsystems.store/app/)
- **GitHub Pages (legacy/fallback):** deployed by [`pages.yml`](.github/workflows/pages.yml) with the app under `/chat-app/app/`

Browser push notifications require HTTPS (or `localhost`), the app's service worker at `/app/service-worker.js`, a browser with Push API support, and notification permission enabled in **Settings → Notifications**. Safari/iOS and private/incognito modes depend on browser support and OS policy.

### In-app updates

Android release builds check GitHub Releases every six hours in the background. When a newer `CORE` version is available, BRO downloads the arm64 APK, validates that the file is a ZIP/APK and matches the release asset's `sha256:` digest, then hands it to the Android package installer. If no APK asset is available, the release page opens in the browser instead.

Build-only releases keep the same `CORE` and advance `BUILD`, so they do not trigger in-app update prompts; they exist for fresh sideload installs. Local builds without the `APP_VERSION` define do not prompt. The comparison and verification logic is in `lib/services/app_update.dart`.

---

## Uninstallation

If you no longer want BRO on a device, or you need to switch to a build signed with a different key:

1. Open Android **Settings → Apps** (or **Applications**) and find **BRO**.
2. Tap **Uninstall** and confirm. You can also uninstall from the launcher or a file manager.
3. Check the application list once to make sure no old copy remains.

Uninstalling removes local app data from the device — cached conversations, drafts, secure-storage entries and preferences. Your account, messages and uploaded media remain on the server. To remove your account data, use **Settings → Security & account → Account → delete account** before uninstalling, or contact support.

Builds signed with a different key cannot install over an existing app; Android reports errors such as `App not installed`, `INSTALL_FAILED_UPDATE_INCOMPATIBLE` or `signatures do not match previously installed version`. Uninstall the existing copy first, then install the new build.

---

## Important Links

### Community

- [BRO website](https://bro.omixsystems.store)
- [GitHub Issues](https://github.com/marvel-254/chat-app/issues) — bug reports and feature requests
- [Support email](mailto:hello@omixsystems.store)
- [System status](https://status.omixsystems.store)
- [Help center](https://help.omixsystems.store)
- [Facebook](https://www.facebook.com/profile.php?id=100094450200931)
- [Instagram](https://www.instagram.com/marvelmiscellany254/)
- [LinkedIn](https://www.linkedin.com/in/gideon-langat-5b32b3301)
- [TikTok](https://www.tiktok.com/@marvelmiscellany123)
- [YouTube](https://www.youtube.com/@OMIXDIGITAL)

### Wikis and documentation

- [BRO GitHub Wiki](https://github.com/marvel-254/chat-app/wiki)
- [Migration Rollout](https://github.com/marvel-254/chat-app/wiki/Migration-Rollout)
- [HANDOFF.md](HANDOFF.md) — architecture, storage flow, migrations, local setup and release operations
- [Supabase CI/CD](docs/supabase-ci-cd.md)
- [Security, calls and push rollout guide](docs/security-calls-push.md)
- [Threat model](docs/THREAT_MODEL.md)
- [App lock security](docs/app_lock_security.md)
- [Calls lifecycle](docs/CALLS_LIFECYCLE.md)
- [Sentry source maps](docs/SENTRY.md)
- [Auth look pass](docs/auth-look-pass.md)

### Miscellaneous

- [FAQ](https://bro.omixsystems.store/faq.html)
- [Privacy policy](https://bro.omixsystems.store/legal/privacy.html)
- [Terms of service](https://bro.omixsystems.store/legal/terms.html)
- [Cookie policy](https://bro.omixsystems.store/legal/cookie.html)
- [Contact](https://bro.omixsystems.store/contact.html)
- [Blog](https://bro.omixsystems.store/blog/)
- [Release history](https://github.com/marvel-254/chat-app/releases)
- [Verification report](docs/VERIFICATION_REPORT.md)
- [Prioritized issues](docs/PRIORITIZED_ISSUES.md)
- [Performance baseline](docs/performance/BASELINE.md)

### Security

- [Security, calls and push rollout guide](docs/security-calls-push.md) — project gates, messaging threat model, call session authority, TURN, push and validation matrix
- [E2EE architecture notes](docs/E2EE_ARCHITECTURE.md) — candidate protocols and gaps; no usable E2EE transport ships
- [App lock security](docs/app_lock_security.md)
- [Threat model](docs/THREAT_MODEL.md)

### Architecture and design documents

<details>
<summary>Show the full documentation index</summary>

- [Chat improvement plan](docs/CHAT_IMPROVEMENT_PLAN.md)
- [Next features plan](docs/NEXT_FEATURES_PLAN.md)
- [Issue execution plan](docs/issue-execution-plan.md)
- [Overhaul checklist](docs/OVERHAUL_CHECKLIST.md)
- [Auth hardening plan](docs/AUTH_HARDENING_PLAN.md)
- [Calls](docs/CALLS.md)
- [BRO calls audit](docs/BRO_CALLS_AUDIT.md)
- [Push](docs/PUSH.md)
- [BRO Posts plan](docs/BRO_POSTS_PLAN.md)
- [BRO Posts competitive audit](docs/BRO_POSTS_COMPETITIVE_AUDIT.md)
- [Navigation redesign design spec](docs/navigation-redesign/DESIGN_SPEC.md)
- [Navigation audit and architecture](docs/navigation-redesign/NAV_AUDIT_AND_ARCHITECTURE.md)
- [Desktop circles plan](docs/DESKTOP_CIRCLES_PLAN.md)
- [Status UI upgrade plan](docs/STATUS_UI_UPGRADE_PLAN.md)
- [Premium onboarding audit](docs/premium-onboarding-audit.md)
- [Linked devices](docs/linked-devices.md)
- [App entry loading](docs/APP_ENTRY_LOADING.md)
- [Update system audit](docs/audit_update_system.md)
- [Performance final report](docs/performance/FINAL_REPORT.md)
- [Performance measurements](docs/performance/MEASUREMENTS.md)
- [Redis cache operations](docs/performance/REDIS_CACHE_OPS.md)
- [Redis setup runbook](docs/performance/REDIS_SETUP_RUNBOOK.md)

</details>

---

## Debugging

Errors, crashes and performance traces from user devices are sent to Sentry (organization `omix-systems`, project `bro`). Release metadata uses `bro@<version>` with the build number after `+` as `dist` (for example `bro@1.5.2+24`, dist `24`). Web source maps are uploaded by the Pages workflow when `SENTRY_AUTH_TOKEN` is configured; see [docs/SENTRY.md](docs/SENTRY.md).

### Android

- Use `adb logcat` to inspect device logs, filtering by the package `com.omixsystems.pulsechat`, or run `flutter logs` while attached to a debug build.
- Debug builds can be produced locally with `flutter run` from a checkout configured with `.env.local`.
- For call issues, in-app diagnostics contain state categories, elapsed seconds, retry counts and candidate types (including relay); they do not include IDs, SDP, IPs or media.
- `./scripts/verify_apk_signing.sh` verifies that built APKs are signed with the release keystore fingerprint.

### Web

- Run `./scripts/build.sh web` and serve `build/web/` over HTTPS or `localhost` so the service worker and Push API are available.
- Use the browser DevTools console, network panel and WebRTC internals (`chrome://webrtc-internals`) when investigating calls. Do not paste SDP, IP addresses or tokens into public issues.
- Web push requires HTTPS or `localhost`, a supported browser, the scoped service worker, and notification permission from Settings.

### Reporting issues

Include the app version from **Settings → About → About App**, platform/device and browser details where relevant, reproduction steps, and text logs or error messages. Issues that only contain partial screenshots of error reports instead of text logs are harder to triage and may be closed.

---

## For Maintainers and Contributors

BRO is proprietary, viewable-source software (see [License](#license)). External code contributions are not accepted unless agreed in advance with the author. Maintainers develop against this repository with the following toolchain and workflow.

### Toolchain

- Flutter `3.47.7` (stable) — pinned in every workflow and used for local builds
- Dart SDK `>= 3.5.0` from `pubspec.yaml`
- Node.js 20 for site scripts and 22 for Supabase tests (per workflow configs)
- Deno `2.9.6` for Supabase Edge Function checks and tests
- Supabase CLI `3.2.0` for migration gate checks
- JDK 17 and the Android SDK (AGP resolves the API 37 platform) for Android builds
- Wrangler for optional Cloudflare Worker/R2 deployment

### Local setup

1. Create a gitignored `.env.local` with the public client values from your Supabase project settings:

   ```sh
   SUPABASE_URL=https://<project-ref>.supabase.co
   SUPABASE_ANON_KEY=<publishable-or-anon-key>
   ```

   `scripts/build.sh` also forwards optional defines such as `CLOUD_STORAGE_URL`, `FIREBASE_WEB_*`, `TURNSTILE_SITE_KEY`, `GIPHY_API_KEY`, `LIVEKIT_*`, `USE_LIVEKIT`, `LIVEKIT_URL` and `CALL_RELAY_ONLY` from the environment or `.env.local`.

2. Install packages and build:

   ```sh
   flutter pub get
   ./scripts/build.sh        # release APK, split per ABI
   ./scripts/build.sh web    # landing page + Flutter web app under /app/
   ```

The app shows a setup message instead of starting with a fake backend endpoint when `SUPABASE_URL` or `SUPABASE_ANON_KEY` is missing. Never put a service-role key into client builds — browser and mobile config values are public publishable/anon values only.

The app defaults to the Supabase Storage backend for new attachments and chat backgrounds. Setting `CLOUD_STORAGE_URL` selects the optional authenticated R2 Worker in `cloudflare/storage`; verify the Worker points at the same Supabase project first. The Worker's signing secret is server-side only.

### Backend and deployment

- Production Supabase project is **`nyx`** (`dbfgyehzgrmsajpwydps`). Migrations live in `supabase/migrations` and must be committed in timestamp order. Link the intended project, review pending migrations, then apply:

  ```sh
  supabase migration list --linked
  supabase db push --linked
  ```

  `supabase db push` changes the linked database; confirm the link first. The `supabase.yml` workflow runs Edge Function checks/tests, DB and Worker tests, and a migration gate. Production deploys are gated by the `SUPABASE_PRODUCTION_DEPLOY_ENABLED` repository variable — when pending migrations exist while the gate is disabled/unset, the gate fails.
- Edge Functions live in `supabase/functions`; tests live in `supabase/tests`.
- Optional R2 storage: edit `cloudflare/storage` and deploy from that directory with `wrangler deploy`. Configure Worker secrets `SUPABASE_ANON_KEY` and `URL_SIGNING_SECRET` in Cloudflare (never commit them). To inspect names without printing values, use `wrangler secret list` and `wrangler r2 bucket list`.
- Vercel project `bro-landing` builds the landing page and Flutter web app under `/app/` using `vercel.json` and `scripts/vercel-build.sh`. Production environment needs `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and for web push `FIREBASE_WEB_API_KEY`, `FIREBASE_WEB_APP_ID`, `FIREBASE_WEB_SENDER_ID`, `FIREBASE_WEB_PROJECT_ID`, `FIREBASE_WEB_VAPID_KEY` (plus any configured `TURNSTILE_SITE_KEY`, `GIPHY_API_KEY`, `PUBLIC_DOWNLOAD_BASE_URL`). Do not set a service-role key there.
- GitHub Pages ([`pages.yml`](.github/workflows/pages.yml)) remains a legacy/fallback deployment, building with `BASE_HREF=/chat-app/app/` and uploading source maps when `SENTRY_AUTH_TOKEN` is set.

### Releases and versioning

- Version scheme is `CORE+BUILD` (for example `1.9.2+2137`). `CORE` changes only for meaningful releases (`patch`, `minor`, `major`); `BUILD` is the monotonic Android `versionCode` base and must never decrease. `scripts/bump_version.sh [none|patch|minor|major]` computes the next version and writes `pubspec.yaml`.
- Pushing to `main` runs [`release.yml`](.github/workflows/release.yml): it finds the highest published build tag, computes the next version, builds signed split APKs, verifies the release signer fingerprint, generates `checksums.txt`, refuses duplicate tags, and publishes the GitHub Release (`v<CORE>+<BUILD>`, non-draft, not prerelease so `/releases/latest` resolves).
- For a meaningful release, dispatch `release.yml` manually with `bump` set to `patch`, `minor`, or `major`; `none` is build-only.
- `build-apk.yml` is a manual smoke build only and does not create releases.
- Signing uses a PKCS12 keystore with matching store and key passwords. If the keystore is regenerated, the app signature changes and users must uninstall old installs first. Keep `pubspec.yaml` and the published tags in sync.

### Required repository secrets and variables

Secrets: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`, `RELEASE_CERT_FINGERPRINT`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `GIPHY_API_KEY`, `SUPABASE_ACCESS_TOKEN`, `SENTRY_AUTH_TOKEN`.

Variables: `FIREBASE_WEB_API_KEY`, `FIREBASE_WEB_APP_ID`, `FIREBASE_WEB_SENDER_ID`, `FIREBASE_WEB_PROJECT_ID`, `FIREBASE_WEB_VAPID_KEY`, `TURNSTILE_SITE_KEY`, `GIPHY_API_KEY`, `PUBLIC_DOWNLOAD_BASE_URL`, `SUPABASE_PRODUCTION_DEPLOY_ENABLED`.

### Site navigation

Every marketing-site page shares one header rendered from `web/_partials/site-header.html`, styled by `web/css/nav.css` and driven by `web/js/site-nav.js` (dropdowns, mobile drawer, scroll-spy, `aria-current`). Edit those three files, then run `node scripts/build-nav.mjs` to re-render the header into each page between `bro:*` markers (both build scripts run it automatically). `node scripts/check-nav.mjs` verifies marker wiring, cross-page header parity and root-absolute asset paths; CI runs it as the `site-nav` job. The unified breakpoint is `920px` — keep `nav.css` and `site-nav.js` in sync.

### Verification

- `flutter analyze --no-fatal-infos` and `flutter test` must be clean.
- `./scripts/build.sh web` must succeed.
- `node scripts/check-nav.mjs` must pass.
- Additional site and SEO scripts live in `scripts/` (`generate_sitemap.py`, `seo_audit.py`, `web-push-config.mjs`).

---

## Forking

BRO is proprietary software; the [LICENSE](LICENSE) prohibits copying, modification, distribution and derivative works without prior written permission. Forking or publicly redistributing it is not permitted. For licensing or partnership inquiries, open an issue at <https://github.com/marvel-254/chat-app/issues> or email <hello@omixsystems.store>.

For internal builds that use a different application identity, review these values:

- Application ID: `applicationId = "com.omixsystems.pulsechat"` in `android/app/build.gradle.kts`
- Deep links and hosts: the `io.bro.chat` scheme and `bro.omixsystems.store` host in `android/app/src/main/AndroidManifest.xml`, plus web links in `web/`
- Web app identity and scope: `web/manifest.json` and `BASE_HREF` (defaults to `/app/` in `scripts/build.sh`)
- Backend: `.env.local`, `supabase/migrations`, Supabase Edge Functions and `cloudflare/storage`
- Release signing: a new PKCS12 keystore with matching store/key passwords and updated GitHub secrets; a new keystore changes the app signature and requires users to uninstall old installs first

Rebranding or distributing a modified build requires written permission from the author.

---

## Credits and Acknowledgements

BRO is built with open-source software and hosted services:

- [Flutter](https://flutter.dev) — UI framework for Android and web
- [Supabase](https://supabase.com) — Auth, Postgres, Realtime, Storage and Edge Functions
- [Firebase Cloud Messaging](https://firebase.google.com/products/cloud-messaging) — push notifications
- [Cloudflare](https://www.cloudflare.com) — Workers, R2 object storage and Realtime TURN relay
- [Vercel](https://vercel.com) — production landing page and web app hosting
- [GitHub](https://github.com) — repository hosting, Releases, Actions and Pages
- [Sentry](https://sentry.io) — error monitoring and source maps
- [LiveKit](https://livekit.io) — optional call stack integration

See `pubspec.yaml` for the full set of Dart/Flutter packages.

---

## License

Copyright © 2026 marvel-254. All Rights Reserved — see [LICENSE](LICENSE).

BRO is proprietary software: the source code is viewable in this repository, but no usage, modification, or distribution rights are granted without prior written permission. The compiled application is provided for personal use via the official GitHub Releases only.

For licensing inquiries, open an issue at <https://github.com/marvel-254/chat-app/issues> or email <hello@omixsystems.store>.
