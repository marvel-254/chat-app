# BRO Statuses Feature — Gap Analysis & Improvement Plan

**Date:** 2026-12-03  
**Current Implementation:** `lib/screens/status_*.dart`, `lib/services/status_feed.dart`, `lib/widgets/status_ring_avatar.dart`, `lib/services/supabase.dart` (status methods)  
**Database:** `supabase/migrations/20261104000000_profile_privacy_presence.sql`, `supabase/migrations/20261116000000_status_views.sql`, `supabase/migrations/20261117010000_close_friends.sql`

---

## Current Feature Inventory

| Category | Features Present | Files |
|----------|------------------|-------|
| **Creation** | Text status, photo/gallery upload, mood emoji (8 options), color washes (background gradients), privacy selector (everyone/contacts/followers/close_friends) | `status_composer.dart` |
| **Consumption** | Full-screen viewer with progress bars, swipe/keyboard nav, auto-advance (2:30 per status), reply-to-chat button, delete own status | `status_viewer.dart` |
| **Feed** | WhatsApp-style grouped threads (mine first, others by newest), ring avatar indicator, time ago/time left, skeleton loading, pull-to-refresh, empty state | `status_screen.dart`, `status_feed.dart`, `status_ring_avatar.dart` |
| **Privacy** | 4 levels: everyone, contacts (1:1 chat participants), followers, close_friends (explicit list) | DB policies, `status_composer.dart` |
| **Expiry** | 24h in DB (`expires_at = now() + interval '24 hours'`), 48h in UI constant | Migration, `status_feed.dart` |
| **Views** | Upsert view tracking (`status_views` table), view count, viewer list for owner, realtime updates | `supabase.dart`, migration |
| **Media** | Photo upload (≤5MB, max 1600px), signed URL generation | `supabase.dart` |

---

## Competitive Benchmark (WhatsApp Status / Instagram Stories / Snapchat)

| Feature | WhatsApp Status | Instagram Stories | Snapchat Stories | **BRO Current** |
|---------|----------------|-------------------|------------------|-----------------|
| **Media Types** | Photo, Video (30s), GIF, Text, Voice note | Photo, Video (60s), Boomerang, Layout, Multi-capture, Text, Music, Polls, Q&A, Links | Photo, Video (60s), Lenses, Filters, Text, Drawing, Stickers, Music | **Photo, Text, Mood only** |
| **Video** | ✅ 30s clips | ✅ 60s clips | ✅ 60s clips | ❌ **Missing** |
| **Voice Notes** | ✅ | ❌ | ✅ | ❌ **Missing** |
| **Drawing/Annotation** | ✅ Pen, emoji, text overlay | ✅ Brush, eraser, neon, highlighter | ✅ Drawing, text, stickers | ❌ **Missing** |
| **Stickers/GIFs** | ✅ Location, time, temp, polls | ✅ Polls, Q&A, quiz, countdown, links, mentions, GIFs, music | ✅ Stickers, GIFs, polls | ❌ **Missing** |
| **Music** | ❌ | ✅ Lyrics, song selection | ✅ Sounds | ❌ **Missing** |
| **Mentions/@tags** | ✅ | ✅ | ✅ | ❌ **Missing** |
| **Links/Swipe-up** | ❌ | ✅ (verified/10k+) | ✅ | ❌ **Missing** |
| **Reactions/Replies** | ✅ Emoji reactions + chat reply | ✅ Emoji reactions + DM reply | ✅ Chat reply | **Chat reply only** |
| **View Analytics** | ✅ View count + viewer list | ✅ View count + viewer list + insights | ✅ Viewer list | ✅ **Has count + list** |
| **Highlights/Save** | ❌ (but can forward) | ✅ Highlights on profile | ✅ Memories/Spotlight | ❌ **Missing** |
| **Archive** | ❌ | ✅ Auto-archive to camera roll | ✅ Memories | ❌ **Missing** |
| **Scheduling** | ❌ | ❌ | ❌ | ❌ **Missing** |
| **Cross-post** | ❌ | ✅ To Facebook, Threads | ❌ | ❌ **Missing** |
| **Live/Real-time** | ❌ | ✅ Live video | ✅ Live | ❌ **Missing** |
| **Text-only Backgrounds** | ✅ Solid colors, gradients | ✅ Create mode (fonts, colors) | ✅ | ✅ **Color washes + mood** |
| **Privacy Granularity** | My contacts / My contacts except / Only share with | Close friends, Custom list | Custom list | **4 levels (good)** |
| **Forward/Share** | ✅ Forward to chat | ✅ Share to DM, add to story | ✅ Send to friends | ❌ **Missing** |
| **Screenshot Detection** | ❌ | ✅ Notifies | ✅ Notifies | ❌ **Missing** |
| **Accessibility** | ✅ Alt text | ✅ Alt text | ✅ | ❌ **Missing** |

---

## Gap Analysis — Categorized by Priority

### 🔴 P0 — Critical Missing (Parity with WhatsApp Status)

| Feature | Effort | Impact | Notes |
|---------|--------|--------|-------|
| **Video status (≤30s)** | High | Critical | Core media type; requires camera recording, compression, playback in viewer |
| **Voice note status** | Medium | High | Reuses existing voice note infrastructure (`record` package, `audioplayers`) |
| **Drawing/Annotation on photos** | High | High | Canvas overlay with pen, eraser, colors; serialize strokes to JSON |
| **Text overlay on media** | Medium | High | Positionable text boxes with font/color/alignment options |
| **Stickers: Location, Time, Temperature** | Medium | Medium | Requires location permission, weather API, time formatting |
| **Poll sticker** | Medium | Medium | 2-4 options, realtime vote tracking, results in viewer list |
| **Mentions (@username)** | Medium | High | Parse `@handle` in text/caption, notify mentioned user, link to profile |
| **Reactions (emoji quick-reply)** | Medium | High | 6-8 emoji taps on viewer screen; store in `status_reactions` table |
| **Forward/Share to chat** | Low | Medium | "Send to..." sheet picking conversations; creates message with status preview |
| **Screenshot notification** | Low | Medium | Detect screenshot via platform channel; notify owner |

### 🟡 P1 — High Value (Differentiation & Engagement)

| Feature | Effort | Impact | Notes |
|---------|--------|--------|-------|
| **Music integration** | High | High | License via Soundtrack/Streaming API; sync lyrics; show in viewer |
| **GIF/Search stickers (Giphy/Tenor)** | Medium | Medium | API integration; search modal; attach to media |
| **Countdown sticker** | Low | Medium | Target datetime; live countdown in viewer |
| **Q&A / Ask me anything** | Medium | Medium | Text input sticker; owner sees responses in viewer list |
| **Link sticker (swipe-up)** | Low | High | URL validation; open in-app browser; track clicks |
| **Close Friends management UI** | Low | High | Already have DB table; need add/remove/list screen |
| **Status Highlights (save to profile)** | Medium | High | `status_highlights` table; show on profile screen; cover image |
| **Auto-save to camera roll** | Low | Medium | Toggle in settings; save posted media to device gallery |
| **Status scheduling** | Medium | Low | `scheduled_at` column; background job to publish |
| **Cross-post to other apps** | High | Low | Share sheet with deep links; not core to BRO |

### 🟢 P2 — Polish & Quality of Life

| Feature | Effort | Impact | Notes |
|---------|--------|--------|-------|
| **Accessibility: Alt text for media** | Low | High | Required for app store compliance; text field in composer |
| **Reduced motion support** | Low | High | Respect `prefers-reduced-motion` for progress bars, auto-advance |
| **Status search/discover** | Medium | Medium | "Explore" tab for public (`privacy=everyone`) statuses |
| **Status replies threading** | Medium | Medium | Group replies by status; show in chat as thread |
| **View insights (time spent, drop-off)** | Medium | Low | Analytics for owner: completion rate, avg view time |
| **Status categories/tags** | Medium | Low | User-defined tags; filter in feed |
| **Collaborative status (multi-user)** | High | Low | Co-authored status; appears on both profiles |
| **Status templates** | Low | Medium | Pre-designed layouts for "Good morning", "Weekend", etc. |

---

## Database Schema Changes Needed

### P0 Additions

```sql
-- 1. Video support
alter table public.statuses
  add column if not exists media_type text not null default 'image'
    check (media_type in ('image','video','voice','text')),
  add column if not exists duration_seconds integer,  -- for video/voice
  add column if not exists thumbnail_path text;       -- video poster frame

-- 2. Drawing/annotation strokes (JSON array of paths)
alter table public.statuses
  add column if not exists strokes jsonb;

-- 3. Text overlays (positioned text boxes)
alter table public.statuses
  add column if not exists text_overlays jsonb;

-- 4. Stickers attached to status
create table if not exists public.status_stickers (
  id uuid primary key default gen_random_uuid(),
  status_id uuid not null references public.statuses(id) on delete cascade,
  type text not null check (type in ('poll','location','time','temperature','countdown','music','link','mention','gif')),
  data jsonb not null,  -- type-specific payload
  position jsonb,       -- {x, y, scale, rotation} normalized 0-1
  created_at timestamptz not null default now()
);
create index on public.status_stickers(status_id);
alter table public.status_stickers enable row level security;
-- RLS: viewers of status can read stickers; owner manages

-- 5. Reactions
create table if not exists public.status_reactions (
  id uuid primary key default gen_random_uuid(),
  status_id uuid not null references public.statuses(id) on delete cascade,
  reactor_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null,  -- unicode emoji
  created_at timestamptz not null default now(),
  unique (status_id, reactor_id, emoji)
);
create index on public.status_reactions(status_id);
alter table public.status_reactions enable row level security;
alter publication supabase_realtime add table public.status_reactions;

-- 6. Mentions
create table if not exists public.status_mentions (
  id uuid primary key default gen_random_uuid(),
  status_id uuid not null references public.statuses(id) on delete cascade,
  mentioned_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (status_id, mentioned_id)
);
create index on public.status_mentions(status_id);

-- 7. Forwards/Shares tracking
create table if not exists public.status_shares (
  id uuid primary key default gen_random_uuid(),
  status_id uuid not null references public.statuses(id) on delete cascade,
  sharer_id uuid not null references auth.users(id) on delete cascade,
  target_conversation_id uuid references public.conversations(id) on delete set null,
  created_at timestamptz not null default now()
);
create index on public.status_shares(status_id);
```

### P1 Additions

```sql
-- 8. Highlights
create table if not exists public.status_highlights (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  cover_media_path text,
  cover_media_type text check (cover_media_type in ('image','video')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.status_highlight_items (
  highlight_id uuid references public.status_highlights(id) on delete cascade,
  status_id uuid references public.statuses(id) on delete cascade,
  position integer not null,
  primary key (highlight_id, status_id)
);
alter table public.status_highlights enable row level security;
-- RLS: public read if owner's profile allows; owner manages

-- 9. Scheduling
alter table public.statuses
  add column if not exists scheduled_at timestamptz,
  add column if not exists published_at timestamptz;

-- 10. Alt text for accessibility
alter table public.statuses
  add column if not exists alt_text text;

-- 11. Music metadata
create table if not exists public.status_music (
  status_id uuid primary key references public.statuses(id) on delete cascade,
  track_id text not null,      -- provider-specific (Spotify/Apple/YouTube)
  provider text not null,      -- 'spotify'|'apple'|'youtube'
  title text not null,
  artist text not null,
  artwork_url text,
  preview_url text,
  start_offset_ms integer default 0,
  duration_ms integer,
  lyrics jsonb                 -- synced lyrics if available
);
```

---

## API / Service Layer Changes

| Method | Current | Needed |
|--------|---------|--------|
| `Supa.createStatus()` | content, mediaPath, mood, privacy | + mediaType, duration, strokes, textOverlays, stickers[], music, scheduledAt, altText |
| `Supa.watchStatuses()` | Returns `List<StatusPost>` | Extend `StatusPost` model with new fields; include reactions, stickers, music |
| `Supa.fetchStatusesOnce()` | Same as above | Same |
| `Supa.recordStatusView()` | upsert `status_views` | Keep; add reaction recording |
| **New** `Supa.addStatusReaction(statusId, emoji)` | — | Insert into `status_reactions` |
| **New** `Supa.removeStatusReaction(statusId, emoji)` | — | Delete from `status_reactions` |
| **New** `Supa.getStatusReactions(statusId)` | — | Select from `status_reactions` grouped by emoji |
| **New** `Supa.addStatusMention(statusId, mentionedId)` | — | Parse `@handle` on create; insert mentions |
| **New** `Supa.shareStatus(statusId, conversationId)` | — | Insert `status_shares`; create message with preview |
| **New** `Supa.createHighlight(title, statusIds)` | — | Insert highlight + items |
| **New** `Supa.addToHighlight(highlightId, statusId)` | — | Insert highlight item |
| **New** `Supa.watchHighlights(userId)` | — | Stream highlights for profile screen |

---

## UI/UX Changes by Screen

### Status Composer (`status_composer.dart`)
- [ ] **Media type selector**: Photo / Video / Voice / Text tabs
- [ ] **Video recording**: Camera with 30s limit, hands-free lock, flip camera, flash
- [ ] **Voice recording**: Reuse `record` package UI; waveform visualization
- [ ] **Drawing mode**: Canvas overlay on photo/video with pen/eraser/color picker
- [ ] **Text tool**: Add movable/resizable text boxes (font, color, alignment, background)
- [ ] **Sticker tray**: Location, Time, Temperature, Poll, Countdown, Music, Link, GIF search, Mentions
- [ ] **Music picker**: Search/select track; set 15s clip; show lyrics sync
- [ ] **Mention autocomplete**: `@` triggers user search (contacts + followers)
- [ ] **Alt text field**: "Describe this photo/video for accessibility"
- [ ] **Schedule toggle**: "Post later" → datetime picker
- [ ] **Save draft**: Auto-save to local storage; restore on reopen

### Status Viewer (`status_viewer.dart`)
- [ ] **Video playback**: Native player with progress bar, tap to pause, mute toggle
- [ ] **Voice playback**: Audio player with waveform, speed control (1x/1.5x/2x)
- [ ] **Sticker rendering**: Poll (tap to vote, show results), Countdown (live), Music (tap to play preview), Link (swipe up / button), Location (tap to open map)
- [ ] **Reaction bar**: Long-press or swipe-up for emoji picker (👍❤️😂😮😢😡); show counts
- [ ] **Reply threading**: "Reply" opens chat with status preview as quote
- [ ] **Forward/Share**: "Send to..." → conversation picker
- [ ] **Screenshot detection**: Platform channel → notify owner via push
- [ ] **Reduced motion**: Disable auto-advance, slow progress bars, static stickers
- [ ] **Accessibility**: TalkBack/VoiceOver labels for all interactive elements

### Status Feed (`status_screen.dart`)
- [ ] **Ring indicator for video/voice**: Different icon/color for media type
- [ ] **Highlight ring**: Gold ring for users with Highlights on profile
- [ ] **Pull-to-refresh**: Keep; add haptic feedback
- [ ] **Empty state**: Promote "Create your first status" with template suggestions
- [ ] **Search/Explore tab** (P1): Public statuses discoverable

### Profile Screen (new integration)
- [ ] **Highlights carousel**: Below bio, above chats
- [ ] **Status ring on avatar**: Already exists; ensure works for highlights too

### Settings
- [ ] **Auto-save to camera roll**: Toggle
- [ ] **Screenshot notifications**: Toggle
- [ ] **Status privacy default**: Default audience for new statuses
- [ ] **Close Friends management**: Add/remove/list screen

---

## Implementation Roadmap

### Phase 1: Media Parity (4-6 weeks)
| Week | Deliverable |
|------|-------------|
| 1-2 | Video recording + playback (camera, compression, viewer) |
| 2-3 | Voice note status (reuse recording infra) |
| 3-4 | Drawing/annotation on photos |
| 4-5 | Text overlay tool |
| 5-6 | Basic stickers: Location, Time, Temperature, Countdown |

### Phase 2: Interaction & Engagement (3-4 weeks)
| Week | Deliverable |
|------|-------------|
| 1 | Poll sticker + realtime votes |
| 1-2 | Reactions (emoji quick-reply) |
| 2 | Mentions (@username) + notifications |
| 2-3 | Forward/Share to chat |
| 3-4 | Music integration (MVP: YouTube audio + static artwork) |

### Phase 3: Retention & Growth (3-4 weeks)
| Week | Deliverable |
|------|-------------|
| 1 | Highlights (save to profile) |
| 1-2 | Close Friends management UI |
| 2 | Auto-save to camera roll |
| 2-3 | Scheduling |
| 3-4 | Screenshot detection + accessibility (alt text) |

### Phase 4: Polish & Advanced (Ongoing)
- GIF search (Giphy/Tenor)
- Q&A sticker
- Link sticker
- Status insights/analytics
- Explore/Discover public statuses
- Collaborative status
- Cross-post

---

## Technical Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| **Video file size / upload latency** | Client-side compression (ffmpeg/transcoder); chunked upload to Supabase Storage; CDN via Netlify Image CDN |
| **Realtime reaction storm** | Debounce client sends; batch server writes; use `realtime` broadcast for UI updates, persist async |
| **Drawing serialization size** | Simplify strokes (Ramer-Douglas-Peucker); limit points; compress JSON |
| **Music licensing** | Start with YouTube audio (already have `youtube_player_iframe`); negotiate later |
| **Platform screenshot detection** | iOS: `UIApplicationUserDidTakeScreenshotNotification`; Android: `ContentObserver` on `MediaStore`; Web: not reliable → skip |
| **Migration complexity** | Add columns with defaults; backfill via script; feature-flag new UI behind `statuses_v2` config |

---

## Metrics to Track

| Metric | Target |
|--------|--------|
| **Status creation rate** (DAU%) | >15% |
| **Status view rate** (DAU%) | >40% |
| **Avg statuses viewed per session** | >5 |
| **Reaction rate** (views with reaction) | >8% |
| **Reply rate** (views → chat) | >5% |
| **Forward rate** | >2% |
| **Highlight creation rate** | >3% of creators |
| **Video adoption** (of media statuses) | >30% |
| **Voice adoption** | >10% |
| **Retention D7/D30** (status creators vs non) | +20% / +15% |

---

## Next Steps

1. **Confirm scope** — Which P0 items for Phase 1?
2. **Design review** — Composer & Viewer mockups for video/voice/drawing
3. **DB migration** — Create migration for Phase 1 schema changes
4. **Prototype** — Video recording + playback in viewer (highest risk)
5. **Feature flag** — `statuses_v2` rollout to 10% → 50% → 100%