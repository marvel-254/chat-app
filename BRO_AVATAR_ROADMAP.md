# 3D Avatar System Modernization Plan

## Status: ✅ Audit Complete | 🚧 Phase 2 In Progress

---

## Current State (Verified via Repository Inspection)

### Working Components
1. **DigitalAvatar.dart** — Flutter CustomPainter-based 2.5D avatar
   - 4 presets: orb, buddy, robot, cat
   - 5 expressions: neutral, happy, wink, surprised, cool
   - 6 accessories: none, glasses, shades, headphones, cap, halo
   - Idle animation with breathing/blinking
   - Tap reaction emoji burst

2. **AvatarConfig.dart** — Configuration model
   - jsonb storage in `profiles` table
   - Factory handles malformed data gracefully
   - All fields optional with defaults

3. **Avatar.dart (chat)** — Integrated in chat UI
   - Message bubbles, user lists
   - Uses DigitalAvatar with digitalConfig

4. **avatar_upload.dart** — Profile photo upload
   - Validates JPEG/PNG/WebP/GIF
   - 5MB max size
   - Updates `profiles.avatar_url`

### Critical Bug Found
**Profile pictures not displaying in chat/chat list**
- `uploadAvatar()` updates `profiles.avatar_url`
- Chat uses `peerAvatarUrl` from RPC
- Likely: `get_conversations_for_user()` doesn't select `avatar_url` from `visible_profiles`

---

## Proposed Changes (Non-Breaking)

### Phase 2: Rendering Architecture Upgrade

#### 1. Add Render Profiles to AvatarConfig
```dart
// NEW FIELD (optional, defaults to 'balanced')
enum AvatarRenderProfile {
  high,    // Full animations, all features
  balanced,// Standard quality/performance  
  lite,    // Reduced animations, simplified materials
  static,  // No animations, fallback rendering
}
```

#### 2. Add Hair Layer Support
- New `hairStyle` config field
- New `hairColor` config field
- Painter draws hair beneath face
- Accessories still work as overlay

#### 3. Animation Throttling System
```dart
// Pause animations when viewport off-screen
@override
void didChangeDependencies() {
  final isVisible = View.of(context).isOpaqueScaleFactor > 0;
  isVisible ? _resumeAnimations() : _pauseAnimations();
}
```

#### 4. Fix Profile Picture Propagation
- Audit `visible_profiles` view in migration
- Ensure it selects `avatar_url`
- Add trigger to refresh on profile update

---

## Database Migration (Non-Breaking)

```sql
-- migrations/2026XXXX_add_avatar_fields.sql

-- No schema changes needed - expand existing jsonb field
-- AvatarConfig.fromJson handles new fields with defaults

-- Example config structure:
{
  "enabled": true,
  "render_profile": "balanced",
  "hair_style": "none", 
  "hair_color": "#FFFFFF",
  "preset": "orb",
  "bodyHex": "#D4FF00",
  ...
}
```

---

## Testing Protocol

### Pre-Implementation
- [ ] Backup current avatar tests
- [ ] Document existing test coverage

### Post-Implementation
- [ ] `flutter test test/widgets/avatar_test.dart`
- [ ] Profile picture upload → appears in chat
- [ ] Chat list scrolls at 60fps on Pixel 4a
- [ ] Animated avatars pause when scrolled off-screen
- [ ] Low-memory simulation (Android Emulator)

---

## Files to Modify

| File | Changes |
|------|---------|
| `lib/models/avatar_config.dart` | Add `renderProfile` field + enum |
| `lib/widgets/digital_avatar.dart` | Add hair layer, throttling logic |
| `lib/screens/chat/widgets/avatar.dart` | Update with new config fields |
| `lib/screens/settings/` | Add profile picture fix verification |

---

## Definition of Done

- [ ] `AvatarConfig` has optional `renderProfile` field
- [ ] `DigitalAvatarPainter` draws hair layer correctly
- [ ] Animations pause when avatar not visible
- [ ] Profile pictures display in chat/chat list
- [ ] All existing tests pass
- [ ] `flutter analyze` clean for avatar files
- [ ] Tested on low-end Android device

---

## Next Phases (Outline)

**Phase 3:** Animation Engine — speaking/listening states, excited/sad expressions  
**Phase 4:** Facial Customization — nose, lips, eyebrows, skin undertones  
**Phase 5:** Clothing System — tops, bottoms, shoes as layers  
**Phase 6:** Performance Optimization — preview caching, LOD, static fallback

---

*This plan preserves backward compatibility while upgrading the avatar ecosystem. Each phase creates isolated, testable changes.*