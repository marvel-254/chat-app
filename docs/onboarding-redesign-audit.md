# Onboarding redesign — audit & plan

**Scope:** `lib/screens/auth/onboarding_screen.dart`, `lib/screens/auth/widgets/onboarding/*`, `lib/ui/onboarding_motion.dart`
**Reference:** `docs/images/onboarding-screens.webp` (one-prop, full-bleed direction), `docs/auth-look-pass.md`

## 1. Audit findings

### Visual / UX

| Severity | Finding | Why it looks off |
| --- | --- | --- |
| High | Every page is wrapped in a 3D-tilted rounded card (`_PremiumOnboardingCard`) inside a `PageView` with `viewportFraction: 0.88` (0.52 on desktop) | On Android the content is squeezed into a floating card with peeking neighbours; on web it becomes a ~1000 px card floating in empty space. The bottom controls are `Positioned` *over* the card, so CTA/indicator/skip can overlap page content. This reads as a slideshow, not an app onboarding. |
| High | Light theme is broken | `CinematicScene`, `AppText.heading`, `AppText.subheading` and `AtmosphericGlow` hardcode dark colours (`P.bg`, `P.text`, `P.muted`, dark olive). In light mode the page stays near-black while buttons/chips follow `ThemeData`. |
| High | Intro page artwork is a placeholder | `_MascotArtwork` is a hand-drawn ring with "BRO" text and a floating `✦` — not the original 3D prop renders (`prop_chat`, `prop_circle`, `prop_bolt`). It breaks the one-prop rule in `docs/auth-look-pass.md`. |
| High | Pages 2–3 use generic Material mock UI | Message bubbles and icon cards do not share the 3D prop look used on login and the reference mock; each page also stacks a second backdrop inside the outer `AuthBackdrop`. |
| Medium | Copy/CTA mismatch | Intro says "Your people. Your space. Your BRO." but the CTA says "Show me groups" with a `group_add` icon. Pages 1–3 labels ("See features", "Personalize") do not match their headlines. Five competing actions existed earlier; the current shell still stacks wordmark + eyebrow + headline + subheadline + artwork + CTA + skip + indicator. |
| Medium | No back affordance | Users can only swipe back; on web there is no previous control and no arrow-key support. Mouse drag on `PageView` is disabled by Flutter's default web scroll behaviour. |
| Medium | Survey page is dense and fragile | Two category headers + six tall chips + skip link live inside a `ListView` inside a card, while bottom controls overlay it. On short Android screens this overflows/gets clipped. `_handleSubmit`/`_submitted` is dead code; "Skip personalization" just adds a fake selection string. |
| Low | Indicator touch targets are 24 px wide | Below the 48 dp accessibility minimum. |
| Low | Duplicate `AuthBackdrop` + `CinematicScene` | The outer gradient/grain is hidden behind the cards; grain/vignette are painted twice per screen. |

### Functional / platform bugs

| Severity | Finding |
| --- | --- |
| High | **Skip is broken in production.** `Skip to sign in` calls `context.go('/login')` without marking onboarding complete. The router in `lib/main.dart` redirects any non-onboarding route back to `/onboarding` while `onboardingCompleted` is false, so Skip bounces back. The widget test passed only because its test router has no redirect. |
| Medium | `FeaturesShowcasePage` starts a 3-second timer that increments `_currentFeature` but never drives the `PageView`; it is dead code and a leak risk. |
| Medium | `PageController` is recreated in `didChangeDependencies` whenever the width crosses the desktop breakpoint, disposing the controller mid-gesture while resizing a web window. |
| Low | `PremiumButton` and `PremiumSelectionChip` are `GestureDetector`s: no button/toggled semantics, no keyboard activation/focus ring, no hover cursor on web. The intro CTA is not reachable by Tab on the web build. `PremiumButton` ignores `reduceMotionOf` for its press animation controller. |
| Low | `goToSignIn`/`goToSignUp` helpers in `onboarding_screen.dart` are unused by the screen. |

### What is good and stays

- Persistence and analytics (`lib/services/onboarding_flags.dart`): survey selections, deep-link page, `markCoreComplete`, event log.
- Deep-link entry (`OnboardingFlags.getDeepLinkPage`) and reduce-motion gating (`reduceMotionOf`).
- `AuthProp` / `AuthArt` 3D prop system (float, parallax, halo, contact shadow).
- Auth entrance as an explicit "Create Account / Sign In" step before login.
- 4-page count (deep links and the survey use pages 0–3).
- `Space Grotesk` via `AppText` and the volt/charcoal brand tokens.

## 2. Borrowed patterns (copied from apps that do onboarding well)

- **Partiful / Linear / Notion mobile:** left-aligned display headline + short subhead, one hero object, lots of breathing room, bottom-pinned volt CTA with a single accent action.
- **Telegram / Signal:** minimal top bar (brand left, Skip right), page-aligned copy that changes with each swipe, no card around the page.
- **Linear / Vercel web:** at desktop width a two-column split — copy column capped at ~480 px on the left, artwork/selection column on the right — instead of stretching one column across 1440 px.
- **Common web onboarding conventions:** back button, keyboard ←/→, clickable progress dots, hover/focus states, mouse-drag support.
- **Trust footer:** "Create an account or sign in · free, no ads" (matches the internal mock and removes sign-in ambiguity).

## 3. Plan (implemented in this pass)

1. **Shell** (`onboarding_screen.dart`)
   - Full-bleed `PageView` (`viewportFraction: 1.0`), no card/3D wrapper, no duplicated backdrop.
   - Top bar: reserved back slot + `CinematicWordmark`, "Skip" on pages 0–2.
   - Bottom bar: accessible progress indicator, pill CTA, trust footer, persistence error card.
   - Web: arrow-key navigation, mouse/trackpad drag, back button, focus states.
   - Fix Skip to persist completion (with error handling) before routing to `/login`.
   - Single `PageController` created in `initState`.
2. **Theme-aware scene** (`CinematicScene`): dark/light background, volt aurora, grain and vignette intensities from `ThemeData`.
3. **Accessible controls**: `PremiumButton` becomes a `FilledButton` pill (Tab/Enter, hover, focus, loading); `PremiumSelectionChip` gets button/selected semantics and InkWell keyboard activation; `PremiumPageIndicator` gets 44×40 hit targets.
4. **Pages** — reference mock copy, one prop per page, shared responsive split layout:
   - Page 0: "For the people who feel like home." — `prop_chat`
   - Page 1: "Your circle. Your rules." — `prop_circle`
   - Page 2: "Fast. Personal. Yours." — `prop_bolt` + compact feature pills (Voice notes / Calls / Groups)
   - Page 3: "Make BRO yours." — selection list in the right column on web, stacked scroll on mobile; "Not sure yet — skip" calls `onSkip`.
5. **Auth entrance**: same pill buttons, wordmark, copy, max 420 px column, scroll-safe on short screens; remove the misleading "or continue with" divider.
6. **Tests**: update copy/labels, assert Skip marks completion, add compact Android and wide web overflow checks, dark and light theme render checks, deep-link still works.

## 4. Round 2 — 3D hero pass

The first pass was flat and card-like. The second pass makes the 3D prop the
hero of each page with a simpler composition:

- **`Hero3DStage`** (`widgets/onboarding/onboarding_hero_3d.dart`): perspective
tilt driven by pointer/drag parallax plus a 10 s idle rotation/float, breathing
volt halo with a purple rim, blurred silhouette for depth, lit pedestal ring
and contact shadow, two drifting sparkles, and a scale/tilt entrance.
- **`OnboardingHeroPage`**: phones use a centered visual-first stack (large 3D
hero, then centered eyebrow/headline/subtitle); web/desktop (>= 900 px) keeps
the two-column split with the hero on the right inside a 1080 px frame.
- **Survey**: centered header with two side-by-side option columns on wide
screens and a single scroll-safe column on phones.
- **Auth entrance**: adds a small mascot 3D stage above the welcome copy.
- **Scene**: adds a soft central spotlight so the hero reads as lit from behind.

Reduce motion still disables the idle loop, pointer tilt and entrance (the
stage renders its rest pose).

## 5. Verification notes

- `flutter analyze` on touched files.
- `flutter test test/onboarding_screen_test.dart`.
- Full test run is blocked in this environment by the `livekit_ffi` native-asset hook downloading from GitHub (times out); the onboarding test does not depend on LiveKit, so it is run with the local LiveKit library cached in the shared hook directory.
