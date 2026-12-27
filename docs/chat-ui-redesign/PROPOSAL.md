# BRO chat app — cross-platform UI proposal

**Status:** reference design proposal. The implementation now applies the proposed adapter and glass treatment; Flutter validation remains a separate prerequisite. No Android APK has been built.

**Revision:** universal glassmorphic treatment applied consistently to the desktop web and Android previews.

> This document is the reference proposal. The implemented Flutter adapter and current validation status are recorded in `icons/README.md`.

## Preview

### Desktop web — glassmorphic

![Glassmorphic desktop workspace proposal](desktop-workspace.png)

[Editable desktop SVG](desktop-workspace.svg) · [PNG preview](desktop-workspace.png)

### Android — glassmorphic

![Glassmorphic Android chat list proposal](android-chats.png)

![Glassmorphic Android conversation proposal](android-conversation.png)

[Editable chat-list SVG](android-chats.svg) · [Editable conversation SVG](android-conversation.svg)

## 1. Icons first

The icon source is [Phosphor](https://phosphoricons.com/), as requested.

- Official Phosphor Core **2.1.1** SVG assets were checked and copied into `icons/regular/` and `icons/fill/`.
- The set contains **78 icon names in both styles (156 SVGs)**, covering the proposal and migrated chat actions.
- The corresponding constants were verified against the official `phosphor_flutter` **2.1.0** source.
- Exact Flutter names, purposes, source links, and usage notes are in [`icons/README.md`](icons/README.md).
- The Phosphor MIT license is included at [`icons/LICENSE`](icons/LICENSE).

### Primary navigation mapping

| Destination | Regular / inactive | Fill / selected |
| --- | --- | --- |
| Chats | `PhosphorIconsRegular.chats` | `PhosphorIconsFill.chats` |
| Groups | `PhosphorIconsRegular.users` | `PhosphorIconsFill.users` |
| Posts | `PhosphorIconsRegular.newspaper` | `PhosphorIconsFill.newspaper` |
| Calls | `PhosphorIconsRegular.phone` | `PhosphorIconsFill.phone` |
| Updates | `PhosphorIconsRegular.broadcast` | `PhosphorIconsFill.broadcast` |

Supporting actions use the same family: `magnifyingGlass` for search, `pencilSimple` for a new conversation, `slidersHorizontal` for settings, `bell` for notifications, `dotsThreeVertical` for overflow, `paperclip` for attachments, `smiley` for emoji, `microphone` for voice, and `paperPlaneRight` for send.

The proposal originally used painter-backed `BroNavIconData`/`BroNavIcon` types. The implementation adapts them to Flutter `IconData`/`Icon` rendering rather than trying to paint Phosphor font glyphs with the existing painters. Phosphor’s flat constants extend `IconData`; duotone is not needed for this direction.

## 2. Design direction

**BRO, but calmer, more spatial, and glassmorphic everywhere.**

The proposal keeps the existing BRO identity and product scope while changing the visual language:

- Retain the dark charcoal surfaces, lime accent, and Space Grotesk typography already present in the app.
- Use one shared glassmorphic surface language on desktop web and Android: translucent tinted panels, soft ambient color, hairline highlights, and restrained blur—not opaque flat panels.
- Reserve lime for selection, unread counts, outgoing messages, and the primary send action. Primary lime actions stay solid so their foreground contrast remains predictable.
- Use Phosphor Regular for inactive icons and Phosphor Fill for selected icons.
- Keep the existing five primary destinations and the current chat, group, post, call, update, offline, attachment, and voice capabilities. No feature removal is proposed.
- Use one responsive shell and one routing model on web and Android; the layout changes with available width rather than becoming two unrelated apps.

### Universal glass tokens

The same visual rules apply to both targets; only the rendering technique changes by platform.

| Token | Shared rule |
| --- | --- |
| Ambient canvas | A dark gradient with restrained purple, blue, and lime radial glows. The static SVG previews simulate the soft blur with gradients. |
| Glass surface | Translucent tinted charcoal in dark mode and white in light mode. Primary surfaces use roughly 58–76% opacity; large canvases may be more transparent. |
| Blur | Use a shared 18 px web / 18 dp Android blur in the implementation, with `BroGlassSurface`/`BackdropFilter` rather than platform-specific effects. |
| Border and highlight | A 1 px white border at 12–16% opacity plus a subtle top sheen. |
| Radius and depth | 16–20 px radii and a soft ambient shadow, without hard opaque cards. |
| Foreground | Text and icons remain opaque. Glass applies to surfaces, never to the readability of labels or message content. |
| Fallback | If blur is unavailable, retain the translucent fill and border and increase opacity for readability. Do not switch to a different flat visual language. |

This is a proposed direction, not a replica of a reference app. No reference app or detailed visual acceptance criteria were supplied.

## 3. Desktop web

### Layout

The preview is a three-pane workspace at 1440 × 900:

1. **Navigation sidebar** — BRO brand, the five primary destinations, Settings, and the signed-in profile.
2. **Conversation list** — search, All/Unread/Groups filters, pinned conversations, previews, timestamps, unread counts, and sync status.
3. **Conversation detail** — contact/group header, call and search actions, message thread, encryption status, and composer.

The proposed wireframe uses a 224 px full sidebar and a 340 px list. The existing design already has a 76 px compact rail and a list/detail `DesktopWorkspaceShell`; implementation should reuse that shell and its 260–360 px list clamp rather than creating a parallel layout system.

Responsive behavior to retain:

- **Below 600 px:** compact, single-pane layout with bottom navigation on root screens.
- **600–959 px:** compact navigation rail and a focused workspace; nested conversation screens keep a clear back path.
- **960 px and above:** navigation plus conversation list and detail workspace.
- **Below 1360 px:** the existing desktop shell can use its compact rail; at wider sizes it can show the full sidebar. The 1200 px theme breakpoint remains available for wide-content treatments, but navigation should not jump between unrelated models.

### Desktop details

- Sidebar, list, header, message cards, and composer share the same glass tokens; ambient color remains visible through the surfaces.
- Selected navigation uses a lime fill with a dark foreground; inactive items use Regular icons and muted text.
- The list has a real search field and text filters, not a row of decorative pills.
- Conversation rows expose pinned state, unread count, read receipts, voice-message previews, and offline status without adding another menu.
- The detail header keeps video, voice, search, and overflow actions visible at desktop width.
- The composer supports attachments, emoji, a draft, and send. An empty composer changes the primary action to voice recording.
- At wide sizes, conversation details can be an optional drawer from the header; the message list and composer must remain usable when it is closed.

## 4. Android APK

The Android previews show the two essential flows: the chat list and an open conversation.

### Chat list

- A compact BRO app bar with search, new-conversation, and overflow actions.
- The app bar, search, conversation cards, and bottom navigation use the same glass tokens as desktop.
- A single-column conversation list with the same search, filters, pinned state, unread badges, and status cues as desktop.
- A five-destination bottom navigation bar on root screens: Chats, Groups, Posts, Calls, and Updates. This keeps every existing primary destination reachable without hiding Posts or Updates behind a new menu.
- No floating compose button is needed because new conversation is already in the app bar.

### Open conversation

- Back, avatar, name, presence, video, voice, and overflow actions in the header.
- A slim offline banner explains that messages will sync later; it does not cover the message thread.
- Incoming bubbles, the attachment card, header, offline banner, and composer use translucent glass surfaces; outgoing lime bubbles remain solid for contrast.
- Incoming and outgoing bubbles have distinct surfaces, timestamps, and read receipts.
- Attachments use a clear file card with a Phosphor download action.
- The composer includes add, text input, emoji, and a dynamic voice/send action. It respects the Android keyboard and safe-area insets.
- Bottom navigation is hidden in the open conversation so the thread and composer get the full height.

### Tablet behavior

Android tablets use the same responsive contracts as the shared Flutter shell: compact navigation and a focused pane below the desktop breakpoint, then the existing list/detail workspace at desktop widths. The open conversation always retains a visible back action when it is not the only pane.

## 5. Shared states and accessibility

| State | Phosphor treatment |
| --- | --- |
| Selected destination | Fill icon + lime foreground/background treatment |
| Inactive destination | Regular icon + muted foreground |
| Sent / read | `check` / `checks` |
| Pending or scheduled | `clock` |
| Offline | `cloudSlash` or `wifiSlash` + explanatory text |
| Syncing / synced | `cloudArrowUp` + status text |
| Retry | `arrowClockwise` |
| Muted microphone / camera | `microphoneSlash` / `videoCameraSlash` |
| End call | `phoneDisconnect` |
| Close or dismiss | `x` |

Additional requirements for implementation:

- Every icon-only action needs a tooltip on desktop and a semantic label on Android.
- Selected navigation must not rely on color alone; use the Fill variant and selected semantics.
- Preserve readable contrast in both dark and light themes. In light mode, use the existing darker lime primary for text/icons rather than placing volt text on white.
- Keep touch targets at least 48 dp on Android and provide keyboard focus/hover states on web.
- Respect reduced-motion settings; the proposed transitions are short fades or slides, not decorative motion.
- Do not place essential status information only in an icon. Offline, sync, and call states need text or semantics.

## 6. Implementation sequence — reference

1. Add `phosphor_flutter: ^2.1.0` to `pubspec.yaml` and run `flutter pub get`.
2. Introduce a small Phosphor adapter for navigation and utility icons. Migrate `AppDestination`, `BroNavIcons`, `NavSidebar`, and `HomeNavBar` without changing route names or badge behavior.
3. Restyle the existing `ResponsiveAppShell`, `DesktopWorkspaceShell`, sidebar, and bottom navigation using the shared glass tokens, `BroGlassSurface`/`BackdropFilter`, and the existing ambient background; keep a readable fallback where blur is unavailable.
4. Apply the new list/detail and composer treatment to the existing chat screens, preserving offline cache, outbox, call, attachment, and Supabase behavior.
5. Add widget/golden coverage for compact, tablet, and desktop layouts; verify icon semantics and light/dark contrast.
6. Run Flutter analysis and tests, then validate desktop web and Android builds. Only after a clean baseline and implementation validation should an Android APK be produced.

Likely integration files are `lib/theme/app_colors.dart`, `lib/widgets/bro_glass_surface.dart`, `lib/widgets/bro_ambient_background.dart`, `lib/widgets/bro_nav_icons.dart`, `lib/navigation/app_destinations.dart`, `lib/screens/navigation/nav_sidebar.dart`, `lib/widgets/home_nav_bar.dart`, `lib/widgets/responsive_app_shell.dart`, `lib/widgets/desktop_workspace_shell.dart`, and the existing chat screens. The implementation has since modified the adapter, shell, navigation, and chat presentation files; routes and feature callbacks were retained.

## 7. Validation boundary

The SVGs and PNGs in this folder are proposal artifacts. Their glass effect is a static simulation; actual backdrop blur still needs platform validation. Flutter is not installed in this workspace, and no Flutter analyzer, test, web build, or APK build has run here. Parser-only syntax checks and static asset checks do not replace those validations. The earlier CI compilation blockers received minimal source fixes, but their CI status is not claimed until a Flutter build runs.
