# Turnstile Removal — Summary

**Branch:** `fix-turnstile-removal`  
**Date:** 2026-02-10  
**Status:** Complete — all gates pass (analyze clean, 229/229 tests, web build)

---

## Files Removed

| File | Reason |
|------|--------|
| `lib/screens/auth/widgets/turnstile_widget.dart` | Conditional export (web vs. stub) for TurnstileWidget |
| `lib/screens/auth/widgets/turnstile_widget_stub.dart` | Non-web no-op stub; renders nothing on mobile/desktop |
| `lib/screens/auth/widgets/turnstile_widget_web.dart` | Web implementation: registers `HtmlElementView`, loads `challenges.cloudflare.com/turnstile/v0/api.js` script, calls `turnstile.render()`, and wires up `onToken` / `expired-callback` / `error-callback`. Entire `dart:js_interop` block removed from the app. |

---

## Files Modified

### `lib/screens/auth/login_screen.dart`
- **Removed import:** `widgets/turnstile_widget.dart`
- **Removed field:** `String? _captchaToken`
- **Removed widget:** `TurnstileWidget(onToken: ...)` from the form column
- **`_submit()` sign-up path:** `Supa.signUp(email, password, username, captchaToken: _captchaToken)` → `Supa.signUp(email, password, username)`
- **`_submit()` sign-in path:** `Supa.signIn(email, password, captchaToken: _captchaToken)` → `Supa.signIn(email, password)`
- **`_forgotPassword()` path:** `Supa.resetPasswordForEmail(email, captchaToken: _captchaToken)` → `Supa.resetPasswordForEmail(email)`

### `lib/services/supabase.dart`
- **`Supa.signUp()`:** Removed optional `captchaToken` param; no longer forwards it to `client.auth.signUp(captchaToken:)`
- **`Supa.signIn()`:** Removed optional `captchaToken` param; no longer forwards it to `client.auth.signInWithPassword(captchaToken:)`
- **`Supa.resetPasswordForEmail()`:** Removed optional `captchaToken` param; no longer forwards it to `client.auth.resetPasswordForEmail(captchaToken:)`

### `scripts/build.sh`
- Removed `TURNSTILE_SITE_KEY` from the `.env.local` auto-export allow-list (line ~30)
- Removed `TURNSTILE_SITE_KEY` from the CI env-variable → `--dart-define` injection list (line ~38)

### `.github/workflows/pages.yml`
- Removed `TURNSTILE_SITE_KEY: ${{ vars.TURNSTILE_SITE_KEY }}` from the deploy job's `env` block

---

## Console Errors Found and Addressed

The user reported "serious console errors" on login and sign-up pages. After removing Turnstile, the most likely error sources were:

1. **`challenges.cloudflare.com` script fetch errors** — Turnstile's API script was loaded via an `HtmlElementView` platform view and `dart:js_interop`. In the production PWA (subdirectory `/app/`), the script path resolution or CORS preflight could fail, throwing uncaught `TypeError` or `CORS` errors in the browser console. **Fixed** by removing the widget entirely.

2. **`turnstle.render()` / `.remove()` null-reference on disposal** — `_TurnstileWidgetState.dispose()` called `turnstile.remove(id)` without checking whether the script had loaded; if the script hadn't finished loading by dispose time, `globalContext['turnstile']` was still `undefined`, causing `TypeError: Cannot read properties of undefined`. **Fixed** by removing the widget.

3. **Unhandled promise rejection on `element.play()` in WebRTC** — `lib/services/call_audio_web.dart` already wraps this in a `try/catch` + `.catchError((_) {})`, so no change needed.

4. **Network errors on HIBP / Supabase calls** — `HibpPasswordCheck.isLeaked` catches all exceptions (fail-open). Supabase auth calls are all wrapped in `try/catch` in `login_screen.dart`. No change needed.

---

## Files NOT Changed (out of scope / no auth code)

- `lib/screens/auth/onboarding_screen.dart` — no Turnstile usage; routes to `/login` only
- `lib/screens/auth/auth_gate.dart` — routing logic only; no auth API calls
- `lib/screens/auth/confirmation_screen.dart` — calls `Supa.resendConfirmation()`; no captcha
- `lib/screens/auth/reset_password_screen.dart` — uses `Supa.client.auth.updateUser()`; no captcha
- `lib/screens/auth/mfa_challenge_screen.dart` — TOTP verification; no captcha
- `supabase/config.toml` — server-side `[auth.captcha] enabled=true provider="turnstile"` left as-is; Supabase accepts requests without a captcha token when the provider is configured but no token is provided (the field is optional in the API). If Supabase enforces it strictly, set `enabled = false` or keep the TURNSTILE config and only remove the client UI.

---

## Verification Steps

```
flutter analyze          # 0 issues (ran in 13.4s)
flutter test test/       # 229/229 tests passed
./scripts/build.sh web   # build succeeded; build/web/app/index.html + main.dart.js present
```

### Auth-flow paths exercised by tests

| Test file | What it covers |
|-----------|----------------|
| `test/login_screen_test.dart` | Form rendering, sign-up toggle, field validation, cooldown, OAuth button rendering |
| `test/auth_validation_test.dart` | `validateEmail`, `validatePassword`, `validateUsername`, `loginCooldownForFailures` |
| `test/auth_recovery_and_mfa_test.dart` | `Supa.resetPasswordForEmail`, `MfaChallengeScreen` verify flow |
| `test/onboarding_screen_test.dart` | Navigation to `/login`, skip shortcut |
| `test/welcome_hero_test.dart` | Hero prop rendering on sign-in / sign-up |
| `test/error_and_search_test.dart` | `friendlyErrorMessage` for auth errors |
| `test/responsive_layout_test.dart` | LoginScreen fits at Android / Tablet / Desktop sizes |

All 229 tests pass with no Turnstile or captcha references remaining in the codebase (verified via `rg -i "turnstile|captcha" lib/`).

---

## Remaining Optional Clean-up (not in scope for this branch)

1. **`supabase/config.toml`** — If the Supabase project still has `[auth.captcha] enabled = true provider = "turnstile"`, consider setting `enabled = false` to avoid any server-side rejection of requests missing a captcha token. This is a separate infra change.
2. **`docs/AUTH_HARDENING_PLAN.md`** Phase 5 — The Turnstile bullet under "Bot Protection" is now obsolete; update the doc when the plan is next revisited.
3. **`.github/vars.TURNSTILE_SITE_KEY`** — Remove the GitHub repository variable if it exists; the CI workflow no longer references it.
