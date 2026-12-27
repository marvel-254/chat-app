# BRO — Android Immersive Navigation & Icon System Redesign

> Historical navigation audit. The current icon implementation uses native Phosphor Regular/Fill `IconData` through `BroNavIcon`; see `../chat-ui-redesign/icons/README.md` for the synchronized mapping.

## Phase 1: Existing Application Audit + Recommended Destination Architecture

Date: 2026-12-21 · Branch: `feat/android-immersive-nav` · Base: `main` (c6aab9b)

---

## 1. Navigation inventory (as audited, pre-change)

### 1.1 Primary destinations (compact Android, pre-change)
`lib/widgets/home_nav_bar.dart` — a stock Material 3 `NavigationBar`
(height 68, flat `#1E1F25` surface, 1px top border, no blur, stock material
icon font, 300ms linear indicator) with four destinations, indices defined
in `lib/navigation/app_destinations.dart` (`AppNav`):

| # | Label   | Route            | Screen                     | Notes |
|---|---------|------------------|----------------------------|-------|
| 0 | Chats   | `/conversations` | `ConversationListScreen`   | Landing for app, deep links, push taps |
| 1 | Groups  | `/groups`        | `GroupsScreen`             | Group invites loaded here (no realtime) |
| 2 | Calls   | `/recent-calls`  | `RecentCallsScreen`        | `Calls.recent` history, per-conversation `missedCallCount` exists |
| 3 | Updates | `/status`        | `StatusScreen`             | `watchStatuses` feed; **no seen/unseen tracking** |

`Settings` is **not** a primary destination on Android (comment in
`settings_home_screen.dart`: "Settings is no longer a primary nav
destination"); it is reached from the Chats app-bar icon, `suggest-friends`,
and on desktop/tablet via the sidebar.

### 1.2 Desktop / tablet (600px+) — `ResponsiveAppShell` + `NavSidebar`
- Tablet (600–959): compact 76px collapsible rail; desktop (≥960): 240px
  sidebar with five items: Chats, Groups, Calls, Updates, **Settings**
  (`/settings` → 12 sub-screens via `settings_routes.dart`).
- Wide desktop (≥1200): `DesktopWorkspaceShell` three-pane
  (rail + list pane + detail pane) for Chats and Groups.

### 1.3 Nested routes (all top-level GoRouter routes)
- `/conversations` → `/chat/:id` (composer keyboard, FAB), `/suggest-friends`
- `/groups` → `/groups/:groupId`; nested: settings tree, `/settings/profile`
- `/recent-calls` → `/call/:conversationId` (active call screen)
- `/status` → `/status/new`, `/status/view/:userId`, `/status/insights/:statusId`
- `/notifications` (center), `/profile/:userId` (self + others;
  own-profile editing = `/settings/profile`), `/friendship-timeline/:userId`
- Auth: `/login`, `/onboarding`, `/reset-password`, `/mfa-challenge`,
  `/confirm`, `/auth/callback`

### 1.4 State, routing, badges
- Routing: `go_router` (URL-based, `context.go` between destinations — no
  stateful tab controller), deep links restore the exact screen; back button
  pops nested routes to the destination.
- Unread data: `Supa.watchConversations()` (realtime + 60s poll) exposes
  per-conversation `unreadCount` and `missedCallCount`.
  `Groups.watchPendingInvites()` (realtime) exposes pending invites.
- Pre-change, **no dock badge existed anywhere** — unread indicators were
  only inside the conversation list tiles.

### 1.5 Android system nav & safe area (pre-change)
- `Scaffold.bottomNavigationBar` (flush bar; system nav bar inset handled by
  Scaffold), `windowSoftInputMode=adjustResize` (keyboard resizes content),
  no haptics, no explicit edge-to-edge override (Flutter default edge-to-edge
  applies on target SDK 35+), no dock keyboard behavior (the dock stayed
  under the keyboard).

### 1.6 Motion
- `ui/motion.dart`: `MotionTokens` (spring mass/stiffness/damping, durations),
  `PressScale`, `FadeSlideIn`, `PulseScale`, `reduceMotionOf` (MediaQuery
  `disableAnimations`, which `main.dart` sets from the app-level
  reduce-motion appearance setting **and** the OS).
- Page transitions: `BroPageTransitionsBuilder` (restrained fade + 2.5% slide,
  disabled on wide desktop / reduced motion).

---

## 2. Recommended destination architecture (kept, not moved)

**Decision: 4 primary destinations — Chats · Groups · Calls · Updates —
unchanged from today's set.**

Reasons against the "drop Chats for Profile" variant:
1. **Chats is the functional anchor.** Initial location, push-notification
   landing, every "new message" action, and `/bestie`/`/explore` redirects
   all resolve to `/conversations`. Removing it would break the app's
   entry-point contract.
2. **There is no dedicated "Profile" primary screen.** Own-profile editing
   lives at `/settings/profile` (a settings sub-screen with edit forms);
   `UserProfileScreen` is a *viewer* (self + others). Adding a Profile tab
   would require inventing a new screen — out of scope and a functional
   relocation the task forbids.
3. Keeping the existing four means zero route/surface churn: no existing
   destination is removed, merged, or relocated.

Destination → badge mapping (new, live data, zero new backend work):
| Destination | Badge source |
|-------------|--------------|
| Chats       | Σ `Conversation.unreadCount` over `watchConversations()` |
| Groups      | `pendingInvites.length` over `Groups.watchPendingInvites()` |
| Calls       | Σ `Conversation.missedCallCount` over `watchConversations()` |
| Updates     | none — statuses have no seen/unseen field; adding one would be a schema change (out of scope). Destination is shown without a badge |

---

## 3. What changed (module map)

| File | Role |
|------|------|
| `lib/widgets/bro_nav_icons.dart` | **Current:** Phosphor Regular/Fill `IconData` values rendered by native Flutter `Icon` through the compatibility `BroNavIcon` adapter; see `../chat-ui-redesign/icons/README.md` |
| `lib/widgets/bro_glass_dock.dart` | **New.** Floating glass dock: 28px frosted `BackdropFilter`, 1px hairline, ambient shadow, spring sliding active pill, animated badges, press pop, haptic tick, keyboard-aware retreat, reduced-motion parity |
| `lib/services/nav_badges.dart` | **New.** `NavBadges` (singleton + `forStreams` test factory) aggregates real unread/missed-call/invite counts from existing streams |
| `lib/widgets/home_nav_bar.dart` | **Rewritten (same name, same API).** Now hosts `BroGlassDock` + live badges; `index` contract preserved |
| `lib/screens/navigation/nav_sidebar.dart` | Desktop/tablet rail now uses the same icon language (no layout change) |

`ResponsiveAppShell` needed **no changes**: it already delegates the compact
bar to `HomeNavBar`, so tablet/desktop layouts, FAB placement, and
`DesktopWorkspaceShell` are untouched (Phase 6).
