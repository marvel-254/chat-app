# Statuses Improvement Plan — Executive Summary

## TL;DR
BRO's statuses are **text + photo + mood only** (WhatsApp 2017 level). Missing: **video, voice, drawing, stickers, reactions, mentions, music, highlights, forwards** — all standard in WhatsApp/IG/Snapchat today.

---

## Current State (✅ Done)
- Text status with color washes
- Photo upload (≤5MB)
- 8 mood emojis
- 4 privacy levels (everyone/contacts/followers/close_friends)
- 24h expiry (DB) / 48h (UI bug)
- View tracking (count + viewer list + realtime)
- Full-screen viewer with progress bars, swipe nav, auto-advance
- Chat reply from viewer
- Ring avatar indicator on feed
- WhatsApp-style grouped feed (mine first)

---

## Missing — Prioritized

### 🔴 Phase 1: Media Parity (Must Have)
| # | Feature | Effort | Why |
|---|---------|--------|-----|
| 1 | **Video status (≤30s)** | 2w | Core media type; 60%+ of WhatsApp statuses are video |
| 2 | **Voice note status** | 1w | Reuses existing voice infra; low effort, high differentiation |
| 3 | **Drawing/annotation** | 2w | Expected on photos; enables creativity |
| 4 | **Text overlay on media** | 1w | Positionable captions; accessibility |
| 5 | **Basic stickers** (Location, Time, Temp, Countdown) | 1w | Contextual, zero-config engagement |

### 🟡 Phase 2: Interaction (High Value)
| # | Feature | Effort | Why |
|---|---------|--------|-----|
| 6 | **Poll sticker** | 1w | Drives replies; realtime votes |
| 7 | **Reactions (emoji quick-reply)** | 1w | Low-friction engagement; 6-tap bar |
| 8 | **Mentions (@username)** | 1w | Viral loop; notifies non-viewers |
| 9 | **Forward/Share to chat** | 3d | Distribution; "send this to..." |
| 10 | **Music (YouTube audio MVP)** | 2w | Cultural relevance; uses existing player |

### 🟢 Phase 3: Retention (Growth)
| # | Feature | Effort | Why |
|---|---------|--------|-----|
| 11 | **Highlights (save to profile)** | 1w | Evergreen content; profile value |
| 12 | **Close Friends UI** | 3d | DB exists; just needs screen |
| 13 | **Auto-save to camera roll** | 2d | User expectation |
| 14 | **Scheduling** | 1w | Power user; creator tool |
| 15 | **Screenshot notification** | 3d | Privacy signal; Snapchat parity |
| 16 | **Accessibility (alt text)** | 2d | App Store compliance |

---

## Database Migrations Needed (Phase 1)

```sql
-- Media type + video/voice support
ALTER TABLE statuses ADD COLUMN media_type TEXT DEFAULT 'image'
  CHECK (media_type IN ('image','video','voice','text'));
ALTER TABLE statuses ADD COLUMN duration_seconds INT;
ALTER TABLE statuses ADD COLUMN thumbnail_path TEXT;

-- Drawing + text overlays
ALTER TABLE statuses ADD COLUMN strokes JSONB;
ALTER TABLE statuses ADD COLUMN text_overlays JSONB;

-- Stickers
CREATE TABLE status_stickers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  status_id UUID REFERENCES statuses(id) ON DELETE CASCADE,
  type TEXT CHECK (type IN ('poll','location','time','temperature','countdown','music','link','mention','gif')),
  data JSONB NOT NULL,
  position JSONB
);
-- RLS + realtime

-- Reactions
CREATE TABLE status_reactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  status_id UUID REFERENCES statuses(id) ON DELETE CASCADE,
  reactor_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  emoji TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE (status_id, reactor_id, emoji)
);
-- RLS + realtime

-- Mentions
CREATE TABLE status_mentions (
  status_id UUID REFERENCES statuses(id) ON DELETE CASCADE,
  mentioned_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
  PRIMARY KEY (status_id, mentioned_id)
);
```

---

## UI Changes by Screen

| Screen | Key Changes |
|--------|-------------|
| **Composer** | Media type tabs (Photo/Video/Voice/Text); drawing canvas; text tool; sticker tray; music picker; mention autocomplete; alt text field; schedule toggle; draft auto-save |
| **Viewer** | Video player (tap pause, mute); voice player (waveform, speed); sticker rendering (poll vote, countdown live, music preview, link button); reaction bar (long-press); forward sheet; screenshot detection; reduced motion support |
| **Feed** | Media-type ring icons; highlight gold ring; explore tab (P2) |
| **Profile** | Highlights carousel (new) |
| **Settings** | Auto-save toggle; screenshot notify toggle; default privacy; Close Friends manager |

---

## Estimated Timeline

| Phase | Weeks | Features |
|-------|-------|----------|
| 1: Media Parity | 6 | Video, Voice, Drawing, Text overlay, Basic stickers |
| 2: Interaction | 4 | Poll, Reactions, Mentions, Forward, Music |
| 3: Retention | 4 | Highlights, Close Friends UI, Auto-save, Scheduling, Screenshot notify, Alt text |
| **Total** | **~14 weeks** | **16 features** |

---

## Quick Wins (Can Ship in 1 Week Each)
1. **Close Friends management screen** — DB table exists, just needs UI
2. **Fix expiry discrepancy** — DB 24h vs UI 48h constant
3. **Auto-save to camera roll** — Toggle + platform gallery save
4. **Reaction bar in viewer** — 6 emojis, realtime counts
5. **Poll sticker** — 2-4 options, vote tracking

---

## Risks
| Risk | Mitigation |
|------|------------|
| Video upload/processing latency | Client-side compression (ffmpeg-wasm or native); chunked upload; Netlify Image CDN for thumbnails |
| Realtime reaction spam | Debounce 500ms; batch writes; optimistic UI |
| Drawing data size | Stroke simplification (RDP algorithm); max 500 points; gzip JSON |
| Music licensing | Start with YouTube audio (fair use preview); negotiate later |
| Screenshot detection | iOS: NotificationCenter; Android: MediaStore ContentObserver; Web: not feasible → skip |

---

## Success Metrics
| Met | Target |
|-----|--------|
| Status creation (DAU%) | >15% |
| Status views (DAU%) | >40% |
| Reactions per view | >8% |
| Reply rate (view→chat) | >5% |
| Video adoption | >30% of media statuses |
| D30 retention (creators vs non) | +15% |

---

## Next Action
**Decide Phase 1 scope** → Create migration → Prototype video recording → Feature flag rollout.