import 'package:supabase_flutter/supabase_flutter.dart';

/// Read receipt preference operations.
///
/// Supports both global (profile-level) and per-conversation read receipts settings.
/// Per-conversation setting takes precedence over global setting.
class ReadReceipts {
  ReadReceipts._();

  static SupabaseClient get _client => Supabase.instance.client;
  static User? get _currentUser => _client.auth.currentUser;

  /// Check whether read receipts are enabled globally for the current user.
  /// Defaults to [true] if the profile cannot be loaded.
  static Future<bool> isEnabled() async {
    final me = _currentUser;
    if (me == null) return true;
    // profiles has no SELECT grant; visible_profiles exposes this flag to self.
    final res = await _client
        .from('visible_profiles')
        .select('read_receipts_enabled')
        .eq('id', me.id)
        .maybeSingle();
    if (res == null) return true;
    return res['read_receipts_enabled'] as bool? ?? true;
  }

  /// Enable or disable read receipts globally for the current user.
  static Future<void> setEnabled(bool enabled) async {
    final me = _currentUser;
    if (me == null) return;
    await _client
        .from('profiles')
        .update({'read_receipts_enabled': enabled})
        .eq('id', me.id);
  }

  /// Check whether read receipts are enabled for a specific conversation.
  /// Returns the per-conversation setting if set, otherwise falls back to global setting.
  static Future<bool> isEnabledForConversation(String conversationId) async {
    final me = _currentUser;
    if (me == null) return true;
    try {
      final res = await _client.rpc('get_effective_read_receipts', params: {
        'p_conversation_id': conversationId,
      });
      return res as bool? ?? true;
    } catch (_) {
      // Fallback to global setting if RPC fails
      return await isEnabled();
    }
  }

  /// Enable or disable read receipts for a specific conversation.
  /// This creates a per-conversation override of the global setting.
  static Future<void> setEnabledForConversation(
    String conversationId,
    bool enabled,
  ) async {
    final me = _currentUser;
    if (me == null) return;
    await _client.rpc('set_conversation_read_receipts', params: {
      'p_conversation_id': conversationId,
      'p_enabled': enabled,
    });
  }

  /// Reset read receipts for a conversation to use the global setting.
  /// Clears the per-conversation override.
  static Future<void> resetForConversation(String conversationId) async {
    final me = _currentUser;
    if (me == null) return;
    await _client.rpc('reset_conversation_read_receipts', params: {
      'p_conversation_id': conversationId,
    });
  }

  /// Check if a conversation has a per-conversation override set.
  static Future<bool> hasConversationOverride(String conversationId) async {
    final me = _currentUser;
    if (me == null) return false;
    final res = await _client
        .from('conversation_participants')
        .select('read_receipts_enabled')
        .eq('conversation_id', conversationId)
        .eq('user_id', me.id)
        .maybeSingle();
    return res?['read_receipts_enabled'] != null;
  }
}
