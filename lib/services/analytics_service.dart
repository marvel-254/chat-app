import 'package:shared_preferences/shared_preferences.dart';

/// Simple analytics service using SharedPreferences for local tracking.
/// Can be extended to send to Firebase Analytics or other analytics providers.
class AnalyticsService {
  AnalyticsService._internal();
  static final AnalyticsService _instance = AnalyticsService._internal();
  static AnalyticsService get instance => _instance;

  SharedPreferences? _prefs;

  /// Initialize preferences
  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  /// Track a post view
  Future<void> trackPostView({
    required String postId,
    required String viewerId,
    required String sessionId,
  }) async {
    if (_prefs == null) await init();

    final key = 'post_view:$postId';
    final count = _prefs!.getInt(key) ?? 0;
    _prefs!.setInt(key, count + 1);
  }

  /// Track a reaction
  Future<void> trackReaction({
    required String postId,
    required String reactionEmoji,
    required String userId,
    required String action, // 'add' or 'remove'
  }) async {
    if (_prefs == null) await init();

    final key = 'reaction:$postId:$reactionEmoji';
    final count = _prefs!.getInt(key) ?? 0;
    _prefs!.setInt(key, count + 1);
  }

  /// Track a post save
  Future<void> trackPostSave({
    required String postId,
    required String userId,
    required bool saved,
  }) async {
    if (_prefs == null) await init();

    final key = 'save:$postId';
    final count = _prefs!.getInt(key) ?? 0;
    _prefs!.setInt(key, saved ? count + 1 : count - 1);
  }

  /// Track a comment
  Future<void> trackComment({
    required String postId,
    required String commentId,
    required String userId,
  }) async {
    if (_prefs == null) await init();

    final key = 'comment:$postId:$commentId';
    final count = _prefs!.getInt(key) ?? 0;
    _prefs!.setInt(key, count + 1);
  }

  /// Get analytics summary
  Map<String, int> getSummary() {
    if (_prefs == null) return {};
    final keys = _prefs!.getKeys();
    final Map<String, int> summary = {};
    for (final key in keys) {
      final count = _prefs!.getInt(key);
      if (count != null) {
        summary[key] = count;
      }
    }
    return summary;
  }
}
