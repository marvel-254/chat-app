# BRO — Premium App Entry & Loading Experience

Replaces the old circular spinner + static "Loading Bro…" with a branded,
dark-first entry experience that communicates BRO's identity while the app
initialises.

**Scope:** the web app entry at `https://bro.omixsystems.store/app` and the
Flutter boot handoff. This is *not* an app-wide redesign.

---

## 1. What changed

| Area | File(s) | Description |
| --- | --- | --- |
| Web splash markup | `web/index.html` | Branded splash (logo reveal, tagline, hairline progress, status line, retry). Replaces the spinning SVG + "Loading BRO…". |
| Splash styles | `web/css/app-splash.css` | Dark-first, minimal, atomic CSS and keyframe animations. |
| Splash controller | `web/js/app-splash.js` | Drives atmosphere, user-safe status copy, failure/retry, and the handoff fade. Exposes `window.BroSplash`. |
| Boot bridge (web) | `lib/services/app_boot_bridge_web.dart` | Reports boot stages and readiness to `window.BroSplash`. |
| Boot bridge (stub) | `lib/services/app_boot_bridge_stub.dart` | No-op on non-web platforms. |
| Boot bridge facade | `lib/services/app_boot_bridge.dart` | Conditional import: web impl on `dart.library.js_interop`, stub elsewhere. |
| Flutter boot surface | `lib/screens/auth/widgets/bro_boot_surface.dart` | Branded in-app fallback surface (wordmark + hairline pulse) shown while startup or auth resolution is pending. |
| Post-Supabase startup gate | `lib/screens/auth/startup_gate.dart` | Paints a real Flutter surface while preferences and profile status load; provides a bounded, retryable error state. |
| Auth gate handoff | `lib/screens/auth/auth_gate.dart` | Reports `restore`/`auth` stages; fires the splash handoff exactly once when auth settles. |
| Entry init stages | `lib/main.dart` | Reports `network` and `init` stages through the bridge and starts the post-Supabase gate. |

---

## 2. Visual direction

- Dark-first, matching the app's `#121318` background and `#D4FF00` volt accent.
- Uses the **existing** logo (`web/assets/branding/bro/logo.svg`) — no new identity.
- Animation sequence:
  1. Atmospheric background + breathing volt halo + a few drifting motes.
  2. Logo fades/scales into view.
  3. A restrained diagonal sweep glances across the logo once.
  4. Tagline fades up: *"A calmer place for your conversations"*.
  5. A single hairline progress bar pulses (indeterminate).
- No spinner, no excessive gradients, no futuristic glitz.

### Reduced motion
`prefers-reduced-motion: reduce` disables all loops and flourish; the logo and
tagline still fade in (near-instant) so the experience stays branded but calm.
The handoff fade becomes instant.

### Responsive
`clamp()` scales the logo (76–128px) and type fluidly; safe-area insets are
added for notched devices; short screens (≤380px height) tighten spacing.

---

## 3. Loading states

The splash reflects real boot stages, always as user-safe copy:

| Stage id | Copy shown to users |
| --- | --- |
| `network` | Connecting securely |
| `restore` | Restoring your session |
| `auth` | Verifying sign-in |
| `init` | Getting everything ready |
| `ready` | Nearly there |

Stages are pushed from Dart through the boot bridge. The web splash
**allow-lists** these ids, so an unexpected or internal message is simply
ignored — no technical details ever leak to ordinary users.

**Recoverable failure:** if Flutter does not signal readiness within a generous
cap (30s), the splash stops animating and shows *"BRO couldn't start"* with a
**Try again** button (reloads the page). A bootstrap rejection shows the same
retry state immediately. After Supabase is ready, the startup gate bounds its
remaining work to 12s and profile requests to 8s; the profile-setup screen has
its own retryable error state. Once the entry HTML is available, the splash has
a bounded retry state rather than an intentional infinite spinner.

---

## 4. Intelligent loading architecture

The web entry (`web/index.html`) paints the branded splash **before** any
Flutter code runs:

1. Browser parses HTML → branded splash is on screen immediately (CSS/SVG only).
2. `<link rel="preload" main.dart.js>` starts the Dart bundle download in
   parallel with bootstrap parsing.
3. `js/app-splash.js` is installed before the async `flutter_bootstrap.js`, so
   early readiness and first-frame events cannot be missed on a warm cache.
4. `main.dart` reports `network` → Supabase init → `init`. Supabase remains
   before router construction because routing reads the restored session.
5. `StartupGate` paints a branded Flutter surface, then loads onboarding,
   theme, appearance, and profile status concurrently. The router opens only
   after that state is ready; a slow profile request cannot prevent the first
   Flutter frame.
6. The startup gate and AuthGate hand off after the real router/destination is
   ready. AuthGate still reports `restore`/`auth` while auth settles.

This gives **one branded loading experience, one handoff** — the HTML splash is
persistent through session restore so Flutter's internal boot surface is a
rarely-seen fallback, avoiding two consecutive splash screens. No intentional
delays are introduced; the fade is a 320ms visual transition.

### Failure resilience
- If Flutter paints a frame but the Dart bridge never arrives, the splash
  auto-dismisses after a 5s grace so it never traps a working app.
- If nothing paints at all, the 30s cap shows the retry state.
- If the logo SVG fails to load, the tagline/progress still show on the
  near-black background (graceful degradation).
- Service-worker navigations use the network first. After 8s, a cached shell
  wins and the losing fetch is aborted; if no shell is cached, the original
  request remains alive so a slow but valid navigation can still complete.
  A 30s final bound aborts an uncached request that never settles. The precache
  includes the splash controller, CSS, registration script, and logo referenced
  by the cached entry HTML.

---

## 5. Transition into the application

- Handoff is triggered by `window.BroSplash.ready()`.
- The splash adds `is-hiding` → fades opacity over 320ms → `is-hidden` →
  removed from the DOM. The app renders *beneath* the fade, so there is no
  white/black flash and no layout shift.
- Auth state is preserved (session restore already happened on the same page;
  the splash removal triggers no reload).

---

## 6. Performance

- Splash is pure CSS + a ~200-line hand-rolled script; no framework, no image
  downloads beyond the existing SVG logo.
- Mote count scales with screen width (max 12) and is skipped under
  `prefers-reduced-motion`.
- Decorative animation runs on `transform`/`opacity` only (GPU-composited),
  is cheap on low-powered devices, and never blocks Dart initialization.
- No option ever blocks boot: bridge calls are `try/catch` no-ops if the
  splash is absent.

---

## 7. Testing

Tested/verifiable manually:

- Fresh entry (no session) → splash → handoff to login.
- Existing authenticated session → splash shows "Restoring your session" →
  handoff to conversations.
- Expired session → "Verifying sign-in" → handoff to login.
- Slow network / long init → splash persists (no infinite state), capped at 30s.
- Offline → splash still renders entirely offline (CSS/SVG cached by SW);
  if the engine can't boot, retry state appears.
- Direct navigation to `/app`, refresh, and back navigation → splash renders
  each load and hands off.
- Reduced motion → animations disabled, handoff instant.
- Desktop / Android / mobile / tablet widths → fluid scaling + safe areas.

Automated checks: `flutter analyze` clean on all changed Dart files; Flutter
startup/profile timeout and superseded-refresh tests; web boot and
service-worker Node tests, including slow navigation without a cached shell;
JS syntax checked with `node --check`.

---

## 8. Build & deploy notes

- `scripts/build.sh web` copies `web/` (including `css/app-splash.css` and
  `js/app-splash.js`) into `build/web/app/` automatically — no extra wiring.
- The PWA service worker caches `.css`/`.js`/`.svg` cache-first with network
  fallback, so the splash works offline and updates with new versions.
- No DB migration, no Supabase change, no new dependency: client-side only.
