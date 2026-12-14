import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/core/supabase.dart';

/// Persistent call preferences stored in Supabase.
class CallSettings {
  CallSettings({
    required this.noiseSuppression,
    required this.backgroundBlur,
  });

  /// Whether to enable WebRTC noise suppression for local audio.
  final bool noiseSuppression;

  /// Whether to blur the local video background during calls.
  final bool backgroundBlur;

  static const String _table = 'user_call_settings';
  static SupabaseClient get _client => Supa.client;

  static Future<CallSettings> load() async {
    try {
      final user = Supa.currentUser;
      if (user == null) {
        return CallSettings(noiseSuppression: true, backgroundBlur: true);
      }

      final row = await _client
          .from(_table)
          .select('*')
          .eq('user_id', user.id)
          .single()
          .maybeSingle();

      if (row == null) {
        return CallSettings(noiseSuppression: true, backgroundBlur: true);
      }

      return CallSettings(
        noiseSuppression: row['noise_suppression'] as bool? ?? true,
        backgroundBlur: row['background_blur'] as bool? ?? true,
      );
    } catch (e) {
      debugPrint('CallSettings.load failed: $e');
      return CallSettings(noiseSuppression: true, backgroundBlur: true);
    }
  }

  static Future<void> save({
    required bool noiseSuppression,
    required bool backgroundBlur,
  }) async {
    try {
      final user = Supa.currentUser;
      if (user == null) return;

      await _client
          .from(_table)
          .upsert(
            {
              'user_id': user.id,
              'noise_suppression': noiseSuppression,
              'background_blur': backgroundBlur,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            onConflict: 'user_id',
          );
    } catch (e) {
      debugPrint('CallSettings.save failed: $e');
    }
  }
}
