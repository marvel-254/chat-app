# BRO Chat — 3D Digital Avatar Technical Assessment

**Date**: December 17, 2026  
**Scope**: Repository reconnaissance and technical assessment of the existing avatar system for modernization

---

## Executive Summary

| Area | Status | Notes |
|------|--------|-------|
| **Current Avatar System** | ✅ **Lightweight 2.5D** | Flutter CustomPainter, not true 3D |
| **Rendering Tech** | ✅ **Flutter-only** | No native 3D dependencies |
| **Asset Format** | ✅ **SVG-style** | Data-driven configs, no meshes |
| **Presets** | ✅ **4 types** | Orb, Buddy, Robot, Cat |
| **Expressions** | ✅ **5 types** | Neutral, Happy, Wink, Surprised, Cool |
| **Accessories** | ✅ **6 types** | None, Glasses, Shades, Headphones, Cap, Halo |
| **Customization** | ⚠️ **Limited** | Only body color, aura color, presets |
| **Profile Picture Bug** | ❌ **Issue** | Avatar not showing in chat/chat list |
| **Database Integration** | ✅ **Supabase JSON** | `profiles.avatar_config` as jsonb |

**Verdict: A solid lightweight avatar system exists. Modernization needs to preserve this while adding depth.**

---

## 1. Current Avatar System Architecture

### Core Files

| File | Purpose | Lines |
|------|---------|-------|
| `lib/widgets/digital_avatar.dart` | Main rendering engine | 689 |
| `lib/models/avatar_config.dart` | Configuration model | 187 |
| `lib/screens/chat/widgets/avatar.dart` | Avatar widget for chat | 96 |
| `lib/services/avatar_upload.dart` | Profile photo upload | 85 |
| `lib/chat/widgets.dart` | Message bubble avatar | 100 |

### Rendering Approach

The current system uses **CustomPaint** to draw "2.5D" avatars:
- ✅ No WebGL/OpenGL/3D dependencies
- ✅ Flutter-native rendering
- ✅ Lightweight (no heavy asset files)
- ❌ Not photorealistic (intentional design choice)
- ❌ Limited customization

---

## 2. AvatarConfig Model Analysis (`avatar_config.dart`)

### Current Fields

```dart
class AvatarConfig {
  final bool enabled;           // Whether to show digital avatar
  final String preset;          // 'orb', 'buddy', 'robot', 'cat'
  final String bodyHex;         // Body color
  final String expression;      // 'neutral', 'happy', 'wink', 'surprised', 'cool'
  final String accessory;       // 'none', 'glasses', 'shades', 'headphones', 'cap', 'halo'
  final String auraHex;         // Glow color
  final String reaction;        // Emoji for tap reaction ('🔥', '😂', etc.)
  final bool animationsEnabled; // Idle bob/breathing/blink
}
```

### Available Presets
- **orb** — Default smooth head
- **buddy** — Larger, friendlier head
- **robot** — Angular, tech aesthetic
- **cat** — Cat ears, round face

### Available Expressions
- **neutral** — Minimal mouth
- **happy** — Upturned smile
- **wink** — Left eye closed
- **surprised** — O-shaped mouth
- **cool** — Swagger smirk

### Available Accessories
- **none** — No accessory
- **glasses** — Frame + lens
- **shades** — Sunglasses no frame
- **headphones** — Modern over-ear
- **cap** — Baseball cap
- **halo** — Glow halo (background)

---

## 3. Database & Storage Integration

### Supabase Table: `profiles`

```sql
-- From initial_schema.sql
avatar_config: jsonb  -- AvatarConfig.toJson()
```

### Storage Buckets

| Bucket | Purpose | Private |
|--------|---------|---------|
| `avatars` | Profile photos | ✅ Yes |
| `chat-files` | Attachments | ✅ Yes |
| `chat-backgrounds` | Chat wallpapers | ✅ Yes |
| `status-media` | Status videos/pics | ✅ Yes |

### Storage Paths
```
avatars/<user_id>/avatar-<uuid>.<ext>
```

### RLS Policy
- Users can read their own `avatar_config`
- Avatar photos use `file_paths.xml` with `external-files-path`

---

## 4. Profile Picture Bug Investigation

### Issue: "Profile pictures are not yet properly displayed in chat and chat list"

**Root Cause Analysis:**

Looking at `supabase.dart` avatar upload:

```dart
static Future<void> uploadAvatar(File file) async {
  // ...validation...
  final upload = await storage.from('avatars').upload(
    'profiles/$uid/${file.uri.pathSegments.last}',
    file.readAsBytesSync(),
  );

  // Updates profiles.avatar_url
  await client.from('profiles').update({...}).eq('id', uid);
}
```

**Problem**: The `UploadAvatar` screen updates `avatar_url` but the **chat list and messages rely on `peerAvatarUrl` from the `get_conversations_for_user()` RPC**, which may:
- Not select `avatar_url` from `visible_profiles` view
- Have stale cache timing
- Not merge avatar_url with avatar_config properly

---

## 5. Integration Points

### Where Avatars Appear

| Location | Widget | Notes |
|----------|--------|-------|
| User Profile | `ProfileScreen` | Shows `DigitalAvatar` + photo toggle |
| Chat List | `followers_following_screen.dart` | Uses `Avatar` widget with `peerAvatarUrl` |
| Chat Header | N/A | Not currently showing avatars |
| Message Bubble | `chat/widgets/avatar.dart` | `MessageBubbleAvatar` with `digitalConfig` |
| Settings → Digital Avatar | `digital_avatar_editor.dart` | Full customization UI |
| Call Screen | N/A | Not showing avatars |

---

## 6. Animation System Analysis

### `DigitalAvatar` Animation Controllers

```dart
late final AnimationController _idle = AnimationController(
  vsync: this,
  duration: const Duration(seconds: 4),
);
late final AnimationController _react = AnimationController(
  vsync: this,
  duration: const Duration(milliseconds: 900),
);
```

### Animation Features

- ✅ **Blink** — During first 8% of idle cycle
- ✅ **Breathing** — Scale 1.0 → 1.024 → 1.0
- ✅ **Bobbing** — Vertical sine motion
- ✅ **Reaction particles** — On-tap emoji burst
- ✅ **Smooth transitions** — Using `AnimatedBuilder`

### Missing Animations

| Animation | Status | Need |
|-----------|--------|------|
| Speaking animation | ❌ Missing | Lip sync / mouth movement |
| Listening animation | ❌ Missing | Forward lean |
| Waving | ❌ Missing | Idle waving |
| Sleeping | ❌ Missing | Closed eyes + still |
| Excited expression | ❌ Missing | Jump/scale |
| Sad expression | ❌ Missing | Frown |

---

## 7. Performance Analysis

### Strengths
- ✅ **No 3D engine** — Flutter GPU rasterization only
- ✅ **CustomPainter** — Lightweight, 60fps on most devices
- ✅ **No asset files** — Configuration is data only
- ✅ **Animation budget** — 4s loop, efficient

### Weaknesses
- ❌ **Animation always running** — No pause when not visible
- ❌ **All avatars animate** — No per-conversation throttling
- ❌ **No caching** — Repaints on every frame change
- ❌ **Single reaction** — No queued reactions

---

## 8. Enterprise Modernization Requirements

### Visual Modernization Goals

| Aspect | Current | Target |
|--------|---------|--------|
| Face Geometry | Basic oval/orb | Stylized with cheeks, jawline, neck |
| Skin Material | Solid gradient | Subsurface scattering effect |
| Eyes | Simple arcs | Sclera, iris, pupil, reflection |
| Hair | N/A | Add hair as base layer (not just accessory) |
| Clothing | N/A | Add body layers (shirts, jackets) |
| Lighting | 2-point (head + specular) | 3-point with environmental |
| Shadows | Contact shadow | Soft drop shadow |
| Reflections | None | Rim light only |

### Customization Expansion

| Category | Current | Needed |
|----------|---------|--------|
| Face Shape | Preset only | Sliders for jaw, cheek, forehead |
| Eyes | Shape/expression only | Color, size, spacing, tilt |
| Eyebrows | None | Shape, thickness, arch |
| Nose | None | Bridge, tip, width |
| Lips | Expression only | Shape, fullness, color |
| Skin Tone | Hex color | Expanded palettes + undertones |
| Hair | Accessory only | Base layer, multiple styles |
| Beard | None | Stubble, mustache, full beard |
| Body | None | Height, build, posture |
| Clothes | None | Top, bottom, shoes, accessories |
| Glasses | Accessory | Frame, lens, color, size |
| Animations | Idle only | Per-expression idle states |

---

## 9. Technical Architecture Recommendations

### Option A: Enhanced Flutter CustomPainter (Recommended)

**Pros:**
- No new dependencies
- Cross-platform compatibility
- Lightweight
- Full control

**Cons:**
- Development time
- Complex for many customization layers

### Option B: Unity/Unreal Integration

**Pros:**
- Full 3D fidelity
- Advanced animations
- VRM/Blendshape support

**Cons:**
- Heavy dependency
- iOS/Android divergence
- Build complexity

### Option C: Three.js/WebView Hybrid

**Pros:**
- WebGL rendering
- Existing web avatar tools
- VRM support

**Cons:**
- WebView performance
- Platform fragmentation
- Offline complications

### Recommended: **Enhanced Flutter CustomPainter**

The existing system is mature and well-architected. A 3D avatar upgrade should:

1. **Expand the painter** to support:
   - Layered body (hair, clothes, accessories)
   - More facial morph targets
   - Better materials (subsurface, reflections)
   - Multiple expression states

2. **Add configuration model**:
   ```dart
   class AvatarConfig {
     // Existing fields...
     
     // New fields for 3D upgrade:
     String? noseShape;
     String? lipShape;
     String? skinUndertone;
     String? hairStyle;
     String? hairColor;
     String? beardStyle;
     String? outfitId;
     String? shoesId;
     // ...more
   }
   ```

3. **Add asset management**:
   - Store clothing/accessory assets in Supabase storage
   - Pre-generated texture combinations for performance
   - CDN caching for popular avatars

---

## 10. Implementation Roadmap

### Phase 1: Foundation (MVP)
- [ ] Fix profile picture bug (check visible_profiles view)
- [ ] Add missing expressions (excited, sad, sleeping)
- [ ] Add speaking/listening animations
- [ ] Add basic body layer (hair overlay)

### Phase 2: Customization Expansion
- [ ] Add face shape sliders
- [ ] Add hair style/color options
- [ ] Add clothing slots (top, bottom, shoes)
- [ ] Add skin tone diversity

### Phase 3: Visual Polish
- [ ] Improve materials (subsurface scattering)
- [ ] Add better lighting model
- [ ] Add environment reflections
- [ ] Add shadow improvements

### Phase 4: Performance
- [ ] Add visible-only animation (pause when off-screen)
- [ ] Add animation priority system
- [ ] Add avatar caching layer
- [ ] Add preloading for chat avatars

---

## 11. File Locations for Implementation

| File | Changes Needed |
|------|----------------|
| `lib/widgets/digital_avatar.dart` | Major rewrite for 3D layers |
| `lib/models/avatar_config.dart` | Add new customization fields |
| `lib/screens/auth/login_screen.dart` | Not needed (already cleaned) |
| `lib/screens/settings/` | Add 3D avatar editor |
| `lib/screens/chat/widgets/avatar.dart` | Update with new config |
| `lib/services/avatar_upload.dart` | Add asset upload for clothes/hair |
| `supabase/migrations/` | Add avatar asset tables |

---

## 12. Supabase Schema Recommendations

### New Tables

```sql
-- Hair styles
CREATE TABLE avatar_hair (
  id text PRIMARY KEY,
  name text,
  color_variants jsonb,
  texture_path text
);

-- Outfits
CREATE TABLE avatar_outfits (
  id text PRIMARY KEY,
  name text,
  type text, -- top, bottom, shoes, accessory
  texture_path text
);
```

### Profile Table Update
```sql
ALTER TABLE profiles
ADD COLUMN avatar_config_3d jsonb DEFAULT '{}';
```

---

## Verdict

**The existing avatar system is a solid foundation.** It uses an elegant 2.5D approach that's lightweight, performant, and works everywhere. The modernization should:

1. **Preserve the current working system** (don't break existing users)
2. **Enhance the painter** for layered 3D aesthetics
3. **Add configuration fields** for new customization options
4. **Fix the display bug** first (critical)
5. **Gradually expand** visual features

**Don't throw away the existing architecture** — it's designed for Bro's aesthetic and performs well on mobile.

---

*Report generated by autonomous analysis. No code changes made.*