import 'package:shared_preferences/shared_preferences.dart';

/// Keys for onboarding-related persistent flags.
class OnboardingFlags {
  OnboardingFlags._();

  // Core onboarding completion
  static const _coreComplete = 'bro_onboarding_seen';

  // Progressive feature flags (shown after core onboarding)
  static const _circlesSeen = 'bro_onboarding_circles_seen';
  static const _musicSeen = 'bro_onboarding_music_seen';
  static const _statusSeen = 'bro_onboarding_status_seen';
  static const _callsSeen = 'bro_onboarding_calls_seen';
  static const _discoverSeen = 'bro_onboarding_discover_seen';

  // Deep-link entry tracking
  static const _deepLinkPage = 'bro_onboarding_deep_link_page';

  // Quick survey response
  static const _surveySelections = 'bro_onboarding_survey_selections';

  static Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  // Core
  static Future<bool> isCoreComplete() async =>
      (await _prefs()).getBool(_coreComplete) ?? false;

  static Future<void> markCoreComplete() async =>
      (await _prefs()).setBool(_coreComplete, true);

  // Progressive feature nudges
  static Future<bool> hasSeenCirclesNudge() async =>
      (await _prefs()).getBool(_circlesSeen) ?? false;

  static Future<void> markCirclesNudgeSeen() async =>
      (await _prefs()).setBool(_circlesSeen, true);

  static Future<bool> hasSeenMusicNudge() async =>
      (await _prefs()).getBool(_musicSeen) ?? false;

  static Future<void> markMusicNudgeSeen() async =>
      (await _prefs()).setBool(_musicSeen, true);

  static Future<bool> hasSeenStatusNudge() async =>
      (await _prefs()).getBool(_statusSeen) ?? false;

  static Future<void> markStatusNudgeSeen() async =>
      (await _prefs()).setBool(_statusSeen, true);

  static Future<bool> hasSeenCallsNudge() async =>
      (await _prefs()).getBool(_callsSeen) ?? false;

  static Future<void> markCallsNudgeSeen() async =>
      (await _prefs()).setBool(_callsSeen, true);

  static Future<bool> hasSeenDiscoverNudge() async =>
      (await _prefs()).getBool(_discoverSeen) ?? false;

  static Future<void> markDiscoverNudgeSeen() async =>
      (await _prefs()).setBool(_discoverSeen, true);

  // Deep-link page (for invite flows)
  static Future<int?> getDeepLinkPage() async {
    final prefs = await _prefs();
    final val = prefs.getInt(_deepLinkPage);
    if (val != null) {
      await prefs.remove(_deepLinkPage); // Consume once
    }
    return val;
  }

  static Future<void> setDeepLinkPage(int page) async =>
      (await _prefs()).setInt(_deepLinkPage, page);

  // Quick survey
  static Future<List<String>> getSurveySelections() async =>
      (await _prefs()).getStringList(_surveySelections) ?? const [];

  static Future<void> setSurveySelections(List<String> selections) async =>
      (await _prefs()).setStringList(_surveySelections, selections);

  // Convenience: check if any progressive nudge is pending
  static Future<bool> hasAnyPendingNudge() async {
    final prefs = await _prefs();
    return !(prefs.getBool(_circlesSeen) ?? false) ||
        !(prefs.getBool(_musicSeen) ?? false) ||
        !(prefs.getBool(_statusSeen) ?? false) ||
        !(prefs.getBool(_callsSeen) ?? false) ||
        !(prefs.getBool(_discoverSeen) ?? false);
  }

  // Reset all (for testing/debug)
  static Future<void> resetAll() async {
    final prefs = await _prefs();
    await prefs.remove(_coreComplete);
    await prefs.remove(_circlesSeen);
    await prefs.remove(_musicSeen);
    await prefs.remove(_statusSeen);
    await prefs.remove(_callsSeen);
    await prefs.remove(_discoverSeen);
    await prefs.remove(_deepLinkPage);
    await prefs.remove(_surveySelections);
  }
}

/// Simple local event log for onboarding funnel analysis.
class OnboardingAnalytics {
  OnboardingAnalytics._();

  static const _eventPrefix = 'bro_onboarding_event_';

  static Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  static Future<void> logEvent(String name, {Map<String, dynamic>? params}) async {
    final prefs = await _prefs();
    final key = '$_eventPrefix${DateTime.now().millisecondsSinceEpoch}';
    final data = {
      'name': name,
      'timestamp': DateTime.now().toIso8601String(),
      if (params != null) 'params': params,
    };
    await prefs.setString(key, _encode(data));
  }

  static String _encode(Map<String, dynamic> data) {
    // Simple JSON-like encoding for storage
    return data.entries.map((e) => '"${e.key}":"${e.value}"').join(',');
  }

  static Future<List<Map<String, dynamic>>> getEvents() async {
    final prefs = await _prefs();
    final keys = prefs.getKeys()
        .where((k) => k.startsWith(_eventPrefix))
        .toList();
    final events = <Map<String, dynamic>>[];
    for (final key in keys) {
      final raw = prefs.getString(key);
      if (raw != null) {
        // Simple parsing - in production use jsonEncode/jsonDecode
        events.add(_decode(raw));
      }
    }
    // Sort by timestamp
    events.sort((a, b) => (a['timestamp'] as String).compareTo(b['timestamp'] as String));
    return events;
  }

  static Map<String, dynamic> _decode(String raw) {
    // Very simple decode for the encoded format
    final result = <String, dynamic>{};
    final pairs = raw.split(',');
    for (final pair in pairs) {
      final kv = pair.split(':');
      if (kv.length == 2) {
        result[kv[0].replaceAll('"', '')] = kv[1].replaceAll('"', '');
      }
    }
    return result;
  }

  static Future<void> clearEvents() async {
    final prefs = await _prefs();
    final keys = prefs.getKeys()
        .where((k) => k.startsWith(_eventPrefix))
        .toList();
    for (final key in keys) {
      await prefs.remove(key);
    }
  }

  // Convenience event names
  static const eventPageView = 'page_view';
  static const eventNext = 'next';
  static const eventSkip = 'skip';
  static const eventTryDemo = 'try_demo';
  static const eventComplete = 'complete';
  static const eventNudgeShown = 'nudge_shown';
  static const eventNudgeDismissed = 'nudge_dismissed';
}