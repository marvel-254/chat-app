# Statuses Video/Voice Prototype — Implementation Summary

**Date:** 2026-12-03  
**Branch:** `fix-sentry-review`  
**Commit:** `eef6271`  

---

## What Was Built

### 1. Video Status Recording + Playback (Working Prototype)

**Files Changed:**
- `lib/screens/status_composer.dart` — Media type tabs (Photo/Video/Voice/Text), video picker (≤30s), voice recording via existing `VoiceNoteService`
- `lib/screens/status_viewer.dart` — Video playback via `video_player` (`VideoPlayerController.networkUrl`), play/pause overlay, tap zones
- `lib/models/profile.dart` — `StatusPost` extended: `mediaType`, `durationSeconds`, `thumbnailPath`, `strokes`, `textOverlays`; helpers `isVideo`, `isVoice`, `isImage`
- `lib/widgets/status_ring_avatar.dart` — Media-type ring colors: red (video), purple (voice), lime (image/text)
- `lib/services/supabase.dart` — `uploadStatusVideo`, `statusVideoUrl`, `uploadStatusThumbnail`, `createStatus` extended fields
- `pubspec.yaml` — Added `video_player: ^2.9.1`, `chewie: ^1.8.3`

**Migration Created:**
- `supabase/migrations/20261203000000_status_video.sql` — Comprehensive schema (see below)

**Current Behavior:**
- **Composer:** Tap "Video" tab → press record → records ≤30s via camera → shows preview thumbnail → posts
- **Viewer:** Video status plays automatically; tap center for play/pause overlay; swipe left/right for prev/next
- **Feed:** Ring avatars show red ring for video, purple for voice
- **Voice:** Reuses existing `VoiceNoteService`; shows waveform placeholder in viewer

### 2. Close Friends Management Screen (Complete)

**Files Changed:**
- `lib/screens/settings/close_friends_screen.dart` — Full redesign
- `lib/services/supabase.dart` — `listCloseFriends()`, `addCloseFriend()`, `removeCloseFriend()`

**Current Behavior:**
- Privacy card explains the feature
- Search users (uses existing `Supa.searchUsers('')`)
- Tap "+" to add to close friends
- List of current close friends with remove button
- Toast confirmations on add/remove
- Reachable from Account Settings → "Close friends" → `/settings/close-friends`

### 3. Status Viewer Improvements

**New in Viewer:**
- Reaction bar (6 emojis: 👍❤️😂😮😢🔥) — local state only (persistence TODO)
- Share button (stub: "Share to chat - coming soon")
- Music note overlay for statuses with music metadata (detected via `mediaType == 'music'` or mood containing 🎵)
- Video play/pause center overlay
- Tap zones: left edge = prev, right edge = next, center = play/pause (video/voice)

**New in Composer:**
- Sticker tray with 8 placeholders: Location, Time, Temperature, Music, Link, Poll, Countdown, GIF — all show "Coming soon" tooltip
- Media type selector tabs at top
- Each media type shows appropriate input controls

---

## Database Migration Details

**File:** `supabase/migrations/20261203000000_status_video.sql`

### Tables Added/Modified

| Table | Purpose | RLS | Realtime |
|-------|---------|-----|----------|
| `statuses` (altered) | + `media_type`, `duration_seconds`, `thumbnail_path`, `strokes`, `text_overlays` | Existing | Existing |
| `status_stickers` | Stickers on statuses (poll, location, time, temp, countdown, music, link, mention, gif) | ✅ | ✅ |
| `status_reactions` | Emoji reactions per status per user | ✅ | ✅ |
| `status_mentions` | @mentions in statuses | ✅ | ❌ |
| `status_shares` | Forward/share tracking | ✅ | ❌ |
| `status_music` | Music metadata (stub for future) | ✅ | ❌ |

All RLS policies mirror the existing status privacy logic:
- Viewers: same rules as status visibility (owner, everyone, contacts, followers, close_friends)
- Owners: full management
- Realtime enabled on stickers + reactions for live UI updates

---

## Known Limitations / TODOs

| Item | Status | Notes |
|------|--------|-------|
| **Video thumbnail extraction** | ❌ TODO | `thumbnailPath` passed but frame extraction from video not implemented |
| **Reaction persistence** | ❌ Local only | `_toggleReaction` updates local state; needs `Supa.addStatusReaction` |
| **Voice note duration** | ⚠️ Partial | Duration captured but not from audio metadata |
| **Drawing/text overlays** | 🗃️ Schema only | `strokes`, `text_overlays` columns exist; no UI yet |
| **Sticker backend** | 🗃️ Schema only | Tables + RLS exist; composer placeholders only |
| **Mentions parsing** | 🗃️ Schema only | Table exists; no @username parsing in composer |
| **Music integration** | 🗃️ Schema only | Table exists; no picker/search |
| **Share to chat** | ❌ Stub | Button shows toast only |
| **Chewie full-screen player** | ❌ Not used | `chewie` in deps but viewer uses native `VideoPlayerController` |
| **Close friends "contacts" privacy** | ✅ Works | Uses existing `conversation_participants` join |

---

## Analyzer Status

```
flutter analyze
Analyzing fix-sentry-review...
No issues found! (ran in 115.8s)
```

---

## Next Steps (Phase 2+ from Improvement Plan)

### Immediate (Week 1-2)
1. **Video thumbnail extraction** — Use `video_player` to seek to 1s and capture frame, or `ffmpeg_kit_flutter`
2. **Reaction persistence** — Implement `Supa.addStatusReaction` / `removeStatusReaction` + realtime subscription
3. **Voice duration from metadata** — Use `audio_session` or parse M4A header

### Short-term (Week 2-4)
4. **Drawing canvas** — Add drawing overlay in composer for photo/video (use `flutter_signature_pad` or custom `CustomPainter`)
5. **Text overlay tool** — Draggable/resizable text boxes on media
6. **Poll sticker** — Implement vote tracking via `status_stickers` + `status_reactions`
7. **Mentions** — Parse `@handle` in composer, autocomplete from contacts, insert `status_mentions`

### Medium-term (Week 4-8)
8. **Music picker** — YouTube audio search (reuse `youtube_player_iframe`), store in `status_music`
9. **GIF search** — Giphy/Tenor API in sticker tray
10. **Highlights** — Save statuses to profile highlights (new table + profile UI)
11. **Screenshot detection** — iOS `UIApplicationUserDidTakeScreenshotNotification`, Android `ContentObserver`

---

## How to Test

1. Run app: `flutter run`
2. Navigate to Status tab (bottom nav)
3. Tap "+" to create status
4. Swipe through tabs: Photo / Video / Voice / Text
5. **Video:** Tap record → hold ≤30s → release → post
6. **Voice:** Tap mic → record → tap stop → post
7. View status feed — rings should be red (video) / purple (voice)
8. Tap a status to open viewer — video auto-plays, tap center to pause
9. Settings → Close friends → add/remove users
10. Post status with `privacy = close_friends` → only close friends see it

---

## Files Changed Summary

```
M lib/models/profile.dart                 (+26 lines)   — StatusPost model extensions
M lib/screens/status_composer.dart        (+~400 lines) — Media tabs, video/voice pick, sticker tray
M lib/screens/status_viewer.dart          (+~300 lines) — VideoPlayerController, reaction bar, overlays
M lib/screens/status_screen.dart          (+35 lines)   — Add video/voice options to FAB, ring avatar inference
M lib/screens/settings/close_friends_screen.dart  (+327 lines) — Complete redesign
M lib/services/supabase.dart              (+112 lines)  — Video upload, close friends methods
M lib/widgets/status_ring_avatar.dart     (+55 lines)   — Media-type ring colors, fromStatus factory
M pubspec.yaml                            (+2 lines)    — video_player, chewie
A supabase/migrations/20261203000000_status_video.sql  — Full schema
```