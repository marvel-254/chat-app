# BRO — Floating Glass Dock Design Spec

> Historical design spec. Current glass tokens and the Phosphor icon adapter are implemented in `lib/theme/app_colors.dart` and `lib/widgets/bro_nav_icons.dart`; see `../chat-ui-redesign/PROPOSAL.md` and `../chat-ui-redesign/icons/README.md`.

## 2.1 Visual design system

Surface (dark-first, light-adaptive):
| Token | Dark | Light |
|-------|------|-------|
| dock fill | `#14151B` @ 74% | `#FFFFFF` @ 78% |
| hairline border | `#FFFFFF` @ 10% (50% high-contrast) | `#000000` @ 8% (40% high-contrast) |
| ambient shadow | black @ 45%, blur 24, y+10, spread -6 | black @ 16% |
| active pill | `primary @ 14%` fill + `primary @ 28%` 1px border | same, theme-aware |

Geometry:
- Dock: 28px corner radius, height 62px, horizontal margins 16px, bottom
  breathing room 10px. Adaptive: width = viewport (constrained), items
  divide the width equally — no fixed pixel assumptions.
- Active pill: 20px radius, 6px inset per side, full dock height − 12px.

Glass treatment: `BackdropFilter` sigma 28 (single-pass, restrained — chosen
to stay in the low-end Android GPU budget; content behind is the scaffold
background so the blur cost is bounded and static). The 1px hairline +
ambient shadow do the "floating" work; no glow, no gradient fills.

Insets: hosted by `Scaffold.bottomNavigationBar` → system nav-bar inset
(gesture nav: thin 24dp bar; 3-button: 48dp bar) is applied by the
framework; the dock adds 10px of its own. Content body keeps reserved
space (no overlap, per spec).

## 2.2 Icon language
- 24×24 optical grid, 1.7px stroke (scaled per size), rounded caps/joins.
- Four primary glyphs: chat bubble + 3 dots (Chats), three-person circle
  (Groups), handset + signal arcs (Calls), dashed story ring + center dot
  (Updates). Settings: tuned-slider glyph (desktop-only).
- Outlined = inactive; filled = active. Filled variants stay optically
  aligned (same bounding box, same visual mass).
- `CustomPainter`-backed (`BroNavIcon`) — crisp at mdpi..xxxhdpi with no
  bitmap assets and no mixed icon-font libraries.

## 2.3 Interaction spec
- Active indicator: spring slide (spring mass 1, stiffness 220, damping
  18 — the app's existing `MotionTokens.spring`), 320ms cap.
- Icon activation: 220ms ease-out-back scale+fade switcher (0.7→1.0).
- Press: 0.94 scale pop, 120ms.
- Badge: 260ms pop-in (ease-out-back), 99+ cap, `primary` pill.
- Haptic: `HapticFeedback.selectionClick()` on destination change (skipped
  under reduced motion).
- Keyboard: dock slides out (240ms) + fades (180ms) and collapses to zero
  height so the composer owns the space.
- Reduced motion: indicator snaps, no pop/slide/loop; all durations → 0.
