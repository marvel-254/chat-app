# Phosphor icon set for the BRO UI

These SVGs are the design reference for the implemented Flutter icon set. The app renders the corresponding official Phosphor font glyphs through `phosphor_flutter`; it does not need to load these proposal SVGs at runtime.

## Source and license

- Catalog: https://phosphoricons.com/
- Official Flutter package: https://github.com/phosphor-icons/flutter
- Official SVG source: https://github.com/phosphor-icons/core
- Exact SVG archive used: `@phosphor-icons/core` 2.1.1 from the npm registry.
- Flutter constants checked against `phosphor_flutter` 2.1.0.
- License: MIT, Copyright (c) 2023 Phosphor Icons. See `LICENSE`.

Every SVG listed below was checked in both `regular/` and `fill/`. The corresponding constants were also checked in the official Flutter package source. The Flutter app uses `phosphor_flutter: ^2.1.0`.

## Mapping

| UI purpose | SVG basename | Flutter Regular | Flutter Fill |
| --- | --- | --- | --- |
| Back | `arrow-left` | `PhosphorIconsRegular.arrowLeft` | `PhosphorIconsFill.arrowLeft` |
| Retry / sync | `arrow-clockwise` | `PhosphorIconsRegular.arrowClockwise` | `PhosphorIconsFill.arrowClockwise` |
| Notifications | `bell` | `PhosphorIconsRegular.bell` | `PhosphorIconsFill.bell` |
| Muted notifications | `bell-slash` | `PhosphorIconsRegular.bellSlash` | `PhosphorIconsFill.bellSlash` |
| Updates destination | `broadcast` | `PhosphorIconsRegular.broadcast` | `PhosphorIconsFill.broadcast` |
| Camera attachment | `camera` | `PhosphorIconsRegular.camera` | `PhosphorIconsFill.camera` |
| Expand / menu | `caret-down` | `PhosphorIconsRegular.caretDown` | `PhosphorIconsFill.caretDown` |
| Chats destination | `chats` | `PhosphorIconsRegular.chats` | `PhosphorIconsFill.chats` |
| Polls / charts | `chart-bar` | `PhosphorIconsRegular.chartBar` | `PhosphorIconsFill.chartBar` |
| Sent | `check` | `PhosphorIconsRegular.check` | `PhosphorIconsFill.check` |
| Read | `checks` | `PhosphorIconsRegular.checks` | `PhosphorIconsFill.checks` |
| Pending / scheduled | `clock` | `PhosphorIconsRegular.clock` | `PhosphorIconsFill.clock` |
| Sync / upload | `cloud-arrow-up` | `PhosphorIconsRegular.cloudArrowUp` | `PhosphorIconsFill.cloudArrowUp` |
| Offline | `cloud-slash` | `PhosphorIconsRegular.cloudSlash` | `PhosphorIconsFill.cloudSlash` |
| More actions | `dots-three-vertical` | `PhosphorIconsRegular.dotsThreeVertical` | `PhosphorIconsFill.dotsThreeVertical` |
| Download attachment | `download-simple` | `PhosphorIconsRegular.downloadSimple` | `PhosphorIconsFill.downloadSimple` |
| Document attachment | `file` | `PhosphorIconsRegular.file` | `PhosphorIconsFill.file` |
| GIF attachment | `gif` | `PhosphorIconsRegular.gif` | `PhosphorIconsFill.gif` |
| Image attachment | `image` | `PhosphorIconsRegular.image` | `PhosphorIconsFill.image` |
| Checklist | `list-checks` | `PhosphorIconsRegular.listChecks` | `PhosphorIconsFill.listChecks` |
| Search | `magnifying-glass` | `PhosphorIconsRegular.magnifyingGlass` | `PhosphorIconsFill.magnifyingGlass` |
| Voice record | `microphone` | `PhosphorIconsRegular.microphone` | `PhosphorIconsFill.microphone` |
| Muted microphone | `microphone-slash` | `PhosphorIconsRegular.microphoneSlash` | `PhosphorIconsFill.microphoneSlash` |
| Posts destination | `newspaper` | `PhosphorIconsRegular.newspaper` | `PhosphorIconsFill.newspaper` |
| Send | `paper-plane-right` | `PhosphorIconsRegular.paperPlaneRight` | `PhosphorIconsFill.paperPlaneRight` |
| Attachments | `paperclip` | `PhosphorIconsRegular.paperclip` | `PhosphorIconsFill.paperclip` |
| New conversation | `pencil-simple` | `PhosphorIconsRegular.pencilSimple` | `PhosphorIconsFill.pencilSimple` |
| Calls destination | `phone` | `PhosphorIconsRegular.phone` | `PhosphorIconsFill.phone` |
| Voice call | `phone-call` | `PhosphorIconsRegular.phoneCall` | `PhosphorIconsFill.phoneCall` |
| End call | `phone-disconnect` | `PhosphorIconsRegular.phoneDisconnect` | `PhosphorIconsFill.phoneDisconnect` |
| Add / create | `plus` | `PhosphorIconsRegular.plus` | `PhosphorIconsFill.plus` |
| Pinned conversation | `push-pin` | `PhosphorIconsRegular.pushPin` | `PhosphorIconsFill.pushPin` |
| Encryption / security | `shield-check` | `PhosphorIconsRegular.shieldCheck` | `PhosphorIconsFill.shieldCheck` |
| Settings / filters | `sliders-horizontal` | `PhosphorIconsRegular.slidersHorizontal` | `PhosphorIconsFill.slidersHorizontal` |
| Emoji | `smiley` | `PhosphorIconsRegular.smiley` | `PhosphorIconsFill.smiley` |
| Profile / direct message | `user` | `PhosphorIconsRegular.user` | `PhosphorIconsFill.user` |
| New direct conversation | `user-plus` | `PhosphorIconsRegular.userPlus` | `PhosphorIconsFill.userPlus` |
| Groups destination | `users` | `PhosphorIconsRegular.users` | `PhosphorIconsFill.users` |
| Video call | `video-camera` | `PhosphorIconsRegular.videoCamera` | `PhosphorIconsFill.videoCamera` |
| Camera off | `video-camera-slash` | `PhosphorIconsRegular.videoCameraSlash` | `PhosphorIconsFill.videoCameraSlash` |
| No network | `wifi-slash` | `PhosphorIconsRegular.wifiSlash` | `PhosphorIconsFill.wifiSlash` |
| Close / dismiss | `x` | `PhosphorIconsRegular.x` | `PhosphorIconsFill.x` |
| Forward / next | `arrow-right` | `PhosphorIconsRegular.arrowRight` | `PhosphorIconsFill.arrowRight` |
| Collapse left | `caret-left` | `PhosphorIconsRegular.caretLeft` | `PhosphorIconsFill.caretLeft` |
| Expand right | `caret-right` | `PhosphorIconsRegular.caretRight` | `PhosphorIconsFill.caretRight` |
| Chat / conversation | `chat-circle` | `PhosphorIconsRegular.chatCircle` | `PhosphorIconsFill.chatCircle` |
| Accepted / confirmed | `check-circle` | `PhosphorIconsRegular.checkCircle` | `PhosphorIconsFill.checkCircle` |
| Explore / discover | `compass` | `PhosphorIconsRegular.compass` | `PhosphorIconsFill.compass` |
| Missed / unavailable call | `phone-x` | `PhosphorIconsRegular.phoneX` | `PhosphorIconsFill.phoneX` |
| Sign out | `sign-out` | `PhosphorIconsRegular.signOut` | `PhosphorIconsFill.signOut` |
| Dismiss / error | `x-circle` | `PhosphorIconsRegular.xCircle` | `PhosphorIconsFill.xCircle` |

| Reply | `arrow-counter-clockwise` | `PhosphorIconsRegular.arrowCounterClockwise` | `PhosphorIconsFill.arrowCounterClockwise` |
| Active notifications | `bell-ringing` | `PhosphorIconsRegular.bellRinging` | `PhosphorIconsFill.bellRinging` |
| Schedule / event | `calendar-blank` | `PhosphorIconsRegular.calendarBlank` | `PhosphorIconsFill.calendarBlank` |
| Expired / countdown | `clock-countdown` | `PhosphorIconsRegular.clockCountdown` | `PhosphorIconsFill.clockCountdown` |
| History | `clock-counter-clockwise` | `PhosphorIconsRegular.clockCounterClockwise` | `PhosphorIconsFill.clockCounterClockwise` |
| Copy | `copy` | `PhosphorIconsRegular.copy` | `PhosphorIconsFill.copy` |
| Messages / mail | `envelope` | `PhosphorIconsRegular.envelope` | `PhosphorIconsFill.envelope` |
| Visibility | `eye` | `PhosphorIconsRegular.eye` | `PhosphorIconsFill.eye` |
| Audio attachment | `file-audio` | `PhosphorIconsRegular.fileAudio` | `PhosphorIconsFill.fileAudio` |
| Video attachment | `file-video` | `PhosphorIconsRegular.fileVideo` | `PhosphorIconsFill.fileVideo` |
| Report | `flag` | `PhosphorIconsRegular.flag` | `PhosphorIconsFill.flag` |
| Welcome | `hand-waving` | `PhosphorIconsRegular.handWaving` | `PhosphorIconsFill.handWaving` |
| Missing image | `image-broken` | `PhosphorIconsRegular.imageBroken` | `PhosphorIconsFill.imageBroken` |
| Photo library | `images` | `PhosphorIconsRegular.images` | `PhosphorIconsFill.images` |
| Information | `info` | `PhosphorIconsRegular.info` | `PhosphorIconsFill.info` |
| Private / locked | `lock` | `PhosphorIconsRegular.lock` | `PhosphorIconsFill.lock` |
| Unlocked | `lock-open` | `PhosphorIconsRegular.lockOpen` | `PhosphorIconsFill.lockOpen` |
| Scheduled send | `paper-plane-tilt` | `PhosphorIconsRegular.paperPlaneTilt` | `PhosphorIconsFill.paperPlaneTilt` |
| Play playback | `play` | `PhosphorIconsRegular.play` | `PhosphorIconsFill.play` |
| Block | `prohibit` | `PhosphorIconsRegular.prohibit` | `PhosphorIconsFill.prohibit` |
| Share | `share-network` | `PhosphorIconsRegular.shareNetwork` | `PhosphorIconsFill.shareNetwork` |
| AI / enhanced | `sparkle` | `PhosphorIconsRegular.sparkle` | `PhosphorIconsFill.sparkle` |
| Volume | `speaker-high` | `PhosphorIconsRegular.speakerHigh` | `PhosphorIconsFill.speakerHigh` |
| Timer | `timer` | `PhosphorIconsRegular.timer` | `PhosphorIconsFill.timer` |
| Delete | `trash` | `PhosphorIconsRegular.trash` | `PhosphorIconsFill.trash` |
| Outbox | `tray-arrow-up` | `PhosphorIconsRegular.trayArrowUp` | `PhosphorIconsFill.trayArrowUp` |
| Error | `warning-circle` | `PhosphorIconsRegular.warningCircle` | `PhosphorIconsFill.warningCircle` |
## Flutter usage

Use the native Flutter `Icon` widget with `PhosphorFlatIconData` values from the Regular and Fill classes. For example:

```dart
Icon(PhosphorIconsRegular.chats)
Icon(PhosphorIconsFill.chats, color: Color(0xFFD4FF00))
```

`BroNavIconData` now wraps a Phosphor `IconData` value, and `BroNavIcon` renders it with Flutter's native `Icon` widget. The compatibility names keep the existing destination, dock, sidebar, and notification call sites intact. Inactive destinations use Regular; selected destinations use Fill.
