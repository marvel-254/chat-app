---
sessionId: session-261209-184456-pxxo
---

# Requirements

### Overview & Goals
Reshape Settings from the current long profile-and-preferences form into a scannable category hub, with focused destinations and an About App area. Add a safe app-review workflow that sends submissions to admins for approval before any review can appear as a website testimonial.

### Scope
- `/settings` becomes the Settings landing page, organized into clear groups such as Profile, Privacy & Safety, Chats, Notifications, Security, Account, and About App.
- Move existing controls into focused routes while retaining current behavior, persistence, and dedicated destinations for Notifications, Close Friends, Linked Devices, and Digital Avatar.
- Add About App details (version/build), published release notes, update access, and an app-review form.
- Store reviews privately for moderation; only admin-approved and explicitly consented reviews may be exposed for website testimonials.
- The repository contains no testimonial website implementation; implementing its public display is an external integration dependency, not an assumed existing feature.

### Functional Requirements
- Each category row has a clear label, brief description or current-state hint, a usable tap target, and predictable back navigation.
- Preserve all current profile, gaming profile, visibility, chat expiry/background, password/MFA, linked-device, notification, and account-deletion behavior, with destructive account actions clearly separated.
- About App shows the installed app version/build and release notes with loading, empty, retry/error, and external-release fallback states; update installation continues using the existing updater.
- Review submission includes a rating and written review, explicitly asks whether the user consents to public testimonial use, and confirms that submissions remain pending until admin approval.
- Users cannot view or publish other users’ pending reviews or set their own approval state. Admins can inspect submissions and approve or reject them. Only approved, consented fields are eligible for a public website feed.

### Non-Functional Requirements
- Keep layouts responsive within `ResponsiveAppShell`, readable on small phones and wider screens, and consistent with existing theme tokens.
- Respect safe areas, accessible labels/focus order, readable contrast, and touch-target sizing; review content must not leak publicly before approval.

# Technical Design

### Current Implementation
- `lib/screens/settings/account_settings_screen.dart` is a 2,590-line `AccountSettingsScreen`. It loads many profile and preference values through `_loadProfile`, saves profile/chat-background/password values through `_save`, and renders a single constrained scroll form in `ResponsiveAppShell`.
- `lib/main.dart` currently registers `/settings` to `AccountSettingsScreen`, with existing `/settings/notifications`, `/settings/close-friends`, `/settings/linked-devices`, and `/settings/digital-avatar` routes. `AGENTS.md` favors focused route seams instead of expanding `lib/main.dart`; no `lib/routes` module currently exists.
- `lib/services/app_update.dart` reads GitHub Releases and exposes notes through `AppUpdateInfo`, but `latestNewerThan` filters out releases that are not newer than the installed version. `lib/app_constants.dart` provides `appVersion` and `buildNumber`.
- The in-app admin area uses `lib/admin/services/admin_service.dart` and tab-based screens such as `lib/admin/widgets/reports_tab.dart`. No review queue, testimonial table, or website testimonial renderer was found. `web/` contains the Flutter web shell rather than the marketing website.

### Key Decisions
- Use a category hub with focused routes, as selected, rather than a single long page or adaptive two-pane settings UI. This makes the phone experience scannable while preserving clear route/back behavior.
- Keep release-history retrieval separate from update eligibility: About App can show the latest published release notes even when the installed version is current, without changing `AppUpdate.latestNewerThan` semantics.
- Require admin moderation and explicit public-display consent. Reviews remain private while pending/rejected; only approved, consented fields are exposed through a narrow public read contract.
- Keep the settings route definitions in a focused settings route module and have `lib/main.dart` register that seam, consistent with `AGENTS.md`.

### Proposed Structure
- `/settings` is a compact landing page with grouped category rows and concise summaries; existing subroutes remain available and are linked from the appropriate group.
- Focused settings pages own only their related controls. Profile editing and avatar/game profile customization stay together; privacy and Close Friends are grouped; chat preferences/background are grouped; password, MFA, and linked devices are grouped under Security; account deletion stays isolated under Account.
- About App shows installed version/build, release history, an update action, and a route to submit a review. Release metadata uses a dedicated read path over GitHub Releases rather than depending on whether an update is available.
- A Supabase-backed review queue stores reviewer ownership, rating/text, consent, moderation status, and timestamps. Apply user-scoped submission/read rules and an admin-only moderation path; expose only approved, consented public fields.
- Add a moderation tab to the existing admin dashboard. The external website can later consume the approved-only read contract; its source and deployment are outside this repository.

### Architecture Diagram
```mermaid
graph LR
Profile --> SettingsHub
SettingsHub --> ProfileSettings
SettingsHub --> PrivacySettings
SettingsHub --> ChatSettings
SettingsHub --> SecuritySettings
SettingsHub --> AboutApp
SettingsHub --> ExistingSettings
AboutApp --> ReleaseHistory
AboutApp --> ReviewForm
ReviewForm --> PrivateReviewQueue
PrivateReviewQueue --> AdminPanel
AdminPanel --> ApprovedReviews
ApprovedReviews --> ExternalWebsite
```

### File Structure
- Add `lib/routes/settings_routes.dart` as the focused route-registration seam.
- Add Settings landing/category views under `lib/screens/settings/`, including `settings_home_screen.dart` and focused profile, privacy, chat, security, account, About App, and review screens; refactor `account_settings_screen.dart` so its existing responsibilities are split without losing behavior.
- Add a release-history reader under `lib/services/` and an app-review model/service under `lib/models/` and `lib/services/`.
- Add a Supabase migration for review submissions, row-level access, admin moderation, and approved-only public reads.
- Extend the admin dashboard through its existing service/tab pattern, including a review queue service/widget and the dashboard registration point.
- Add focused widget/service tests under `test/` and database-policy checks alongside the project’s existing migration validation approach.

### Risks & Boundaries
- Splitting the existing single `_loadProfile`/`_save` form can accidentally change save timing or leave stale values. Preserve each current Supabase operation and add regression coverage for edits, retries, and navigation.
- The marketing website source is not in this checkout. This plan provides an approved-only data contract but does not claim to implement the website testimonial section; connect that contract when the website repository/API is identified.
- Review text is user-generated content. Admin review, consent, public-field minimization, and role enforcement must be server-enforced rather than relying only on app UI.

### GitHub Issue Tracking
- [#191](https://github.com/marvel-254/chat-app/issues/191) — Settings category hub and focused destinations; updated from the prior broad settings-organization issue.
- [#265](https://github.com/marvel-254/chat-app/issues/265) — Extract existing account preferences into focused Settings pages.
- [#266](https://github.com/marvel-254/chat-app/issues/266) — About App release details and private review submission.
- [#267](https://github.com/marvel-254/chat-app/issues/267) — Admin review moderation and approved-only testimonial reads; depends on #266.

# Testing

### Validation Approach
- Add widget coverage for Settings hub rendering, category-to-route navigation, back behavior, compact/wide shell layouts, and existing routes remaining reachable.
- Add regression tests for moving current settings controls while retaining load/save behavior, including failed-load retry, successful saves, and isolated account deletion confirmation.
- Test About App using stubbed release responses for version/build display, release-note parsing, current-versus-newer releases, empty state, network failure/retry, and update-link behavior.
- Test review submission and moderation states: pending confirmation, rejection, approval, explicit public-use consent, and ensuring only approved/consented data appears in the public read contract.
- Verify Supabase policy/migration behavior for authenticated ownership, denied user moderation/publication, admin-only status changes, and approved-only public access; run Flutter analyze and the relevant test suites.

# Delivery Steps

### ✓ Step 1: Create Settings hub and route seam (#191)
The `/settings` destination becomes a responsive category overview with focused navigation entry points.

- Add `lib/routes/settings_routes.dart` and register its routes from `lib/main.dart` without growing the central route table with each new settings page.
- Add `lib/screens/settings/settings_home_screen.dart` using `ResponsiveAppShell`, grouped category rows, concise summaries, and accessible tap targets.
- Link existing Notifications, Close Friends, Linked Devices, and Digital Avatar destinations from the relevant categories while preserving their current paths.
- Add widget checks for category rendering, route selection, back navigation, and small/wide layouts.

### ✓ Step 2: Split existing settings into focused pages (#265)
Existing profile and preference controls live in focused Settings destinations while preserving their current Supabase behavior.

- Refactor `lib/screens/settings/account_settings_screen.dart` into profile, privacy, chat, security, and account responsibilities under `lib/screens/settings/`.
- Keep profile and gaming/avatar customization together; group visibility and Close Friends under Privacy; group expiry/background under Chats; group password/MFA/devices under Security; keep permanent deletion isolated under Account.
- Preserve current loading, validation, upload, save, error, and retry behavior across the extracted screens and retain existing dedicated settings routes.
- Add regression tests for the high-risk load/save paths, navigation, and account-deletion confirmation.

### * Step 3: Add About App release details and review submission (#266)
About App displays version and release notes and submits private, moderation-pending reviews.

- Add an About App screen showing `appVersion` and `buildNumber` from `lib/app_constants.dart`.
- Add a release-history service that reads GitHub Releases independently of `AppUpdate.latestNewerThan`; provide loading, empty, retry/error, and link-to-release states while leaving updater eligibility unchanged.
- Add a review form and service/model with rating, review text, explicit testimonial consent, and a pending-submission confirmation.
- Add a Supabase migration with ownership-scoped review submission and private-by-default moderation status; test release parsing and review submission/error states.

###   Step 4: Add admin moderation and approved-only testimonial contract (#267)
Admins can moderate submitted reviews, and only approved reviews with consent are available to a public consumer.

- Add a review-queue service and moderation tab to the existing `lib/admin` dashboard patterns.
- Implement admin-authorized approve/reject actions and a minimal public read contract that returns only approved, consented testimonial fields.
- Add migration/policy and tests verifying users cannot read others’ pending reviews or change moderation status and unauthenticated/public readers cannot see unapproved submissions.
- Treat the external marketing-site rendering as a follow-up integration because its source is absent from this repository; keep the approved-only contract ready for that consumer.