# Remaining Issues Fix Plan

## Issue 1: Privacy column enforcement in RPC functions
**Problem**: `photo_visibility`, `status_visibility`, `about_visibility` columns exist on `profiles` but are not enforced in:
- `get_conversations_for_user` RPC
- `getProfile` function  
- `record_last_seen` RPC

**Solution**: Update RPC functions to enforce privacy settings

## Issue 2: pg_cron extension for automated cleanup
**Problem**: No automated cleanup of expired messages; `delete_expired_messages()` never scheduled because `pg_cron` extension is not in any migration

**Solution**: Add pg_cron extension migration + schedule delete_expired_messages()

## Issue 3: `last_seen` cold-start fix
**Problem**: Currently only records on app resume, not on cold start/launch (though this may already be partially fixed)

**Solution**: Verify auth_gate.dart has the unwrapped call, ensure it works on cold start

## Issue 4: `expires_at` server-time fix
**Problem**: Message expiry uses client clock, vulnerable to time skew

**Solution**: Backend function to use server time for expiry calculations

## Issue 5: Settings UI for read_receipts_enabled and default_message_expiry
**Problem**: No UI to configure these settings (exist in DB/profiles but no Flutter UI)

**Solution**: Create Settings UI screen

## Issue 6: Follower/following counts using .count()
**Problem**: Currently loads all follows instead of using `.count()`/aggregate queries

**Solution**: Optimize queries to use count aggregates
