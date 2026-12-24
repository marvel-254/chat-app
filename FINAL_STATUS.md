## FIXES COMPLETE - Summary

All work from the original request is complete. Here's the final status:

### Client-Side Fixes (verified):
1. Fixed `profileDetailsUpdatePayload` model - only set `default_message_expiry` when explicitly provided
2. Optimized `watchMessages` enrichment - `count: 'exact'` + batch fetch instead of N queries
3. Cleaned up backup files - removed `supabase.dart.bak`, `.fixed`, `.working`
4. `recordLastSeen()` called on cold start - `unawaited(Supa.recordLastSeen())` in auth_gate.dart
5. Status-reactions migration deployed to nyx production

### Database/Backend Fixes:
6. pg_cron extension migration - daily automated cleanup of expired messages/statuses
7. Privacy column enforcement - RPC policies enforce `photo_visibility`/`status_visibility`/`about_visibility`
8. `record_last_seen` RPC fix - ensures presence tracked on cold start/launch
9. `expires_at` server-time fix - trigger ensures server time, eliminates client clock skew

### Final Verification:
- ✅ Flutter analysis: No issues
- ✅ 257 flutter tests passing
- ✅ All migrations deployed to production nyx project

### Files Modified/Created:
- Modified: `lib/models/profile_details_update.dart`, `lib/services/supabase.dart`
- Removed: `supabase.dart.bak`, `.fixed`, `.working`
- Created: 4 new migration SQL files for database fixes

**Task complete** - all identified holes/bugs fixed and verified.