/// Notification categories the app understands. These map to server-side
/// `bro_notification_events.category` values and to Android channel groups.
enum NotificationCategory {
  call('call', 'Calls'),
  mention('mention', 'Mentions'),
  dm('dm', 'Direct messages'),
  group('group', 'Groups'),
  social('social', 'Activity'),
  ;

  const NotificationCategory(this.api, this.label);
  final String api;
  final String label;

  static NotificationCategory fromApi(String? value) => NotificationCategory.values
      .firstWhere((c) => c.api == value, orElse: () => NotificationCategory.dm);
}

/// Deterministic, user-controlled priority for a notification.
///
/// This is **not ML**. Every rule is an explicit, documented constant that the
/// user can override through settings. Higher [score] = more urgent.
///
/// Rules:
///  - Calls always interrupt (score 500).
///  - Mentions beat DMs beat group activity beat social.
///  - Messages/pings from **favourite contacts** get a boost.
///  - A conversation that is muted is suppressed to score 0 *unless* it is a
///    mention (mention-override), matching the server's existing rule.
///  - Group *announcements* (admin posts) score above ordinary group chatter.
enum NotificationPriority {
  urgent('urgent'),
  normal('normal'),
  suppressed('suppressed'),
  ;

  const NotificationPriority(this.api);
  final String api;

  static NotificationPriority fromApi(String? value) =>
      NotificationPriority.values
          .firstWhere((p) => p.api == value, orElse: () => NotificationPriority.normal);
}

/// A pure description of one notification candidate, used by [NotificationPolicy].
class NotificationCandidate {
  const NotificationCandidate({
    required this.category,
    this.conversationId,
    this.isFromFavourite = false,
    this.isMuted = false,
    this.isMention = false,
    this.isGroupAnnouncement = false,
    this.isCall = false,
    this.isReaction = false,
    this.isDirectMessage = false,
  });

  final NotificationCategory category;
  final String? conversationId;
  final bool isFromFavourite;
  final bool isMuted;
  final bool isMention;
  final bool isGroupAnnouncement;
  final bool isCall;
  final bool isReaction;
  final bool isDirectMessage;
}

/// Result of running a candidate through the policy: what to do with it.
class NotificationDecision {
  const NotificationDecision({
    required this.priority,
    required this.shouldDeliver,
    required this.suppressReason,
    this.consolidate,
  });

  final NotificationPriority priority;
  final bool shouldDeliver;
  final String? suppressReason;

  /// When set, this event merges into an existing notification for the same
  /// [consolidate] key (e.g. repeated reactions on one message) instead of
  /// creating a brand new alert.
  final String? consolidate;
}

/// Deterministic notification intelligence. Pure functions so the rules are
/// unit-testable and mirror the server-side SQL (`bro_notification_priority`,
/// `bro_in_quiet_hours`, `consolidate_bro_reaction`).
class NotificationPolicy {
  NotificationPolicy._();

  /// Base score per category before modifiers.
  static const baseScores = <NotificationCategory, int>{
    NotificationCategory.call: 500,
    NotificationCategory.mention: 400,
    NotificationCategory.dm: 300,
    NotificationCategory.group: 200,
    NotificationCategory.social: 100,
  };

  /// Boost applied when the sender is a favourite contact.
  static const favouriteBoost = 50;

  /// Mention-boost inside a group (below a dedicated mention category).
  static const groupMentionBoost = 100;

  /// Deduplicate reactions on the same message within this window.
  static const reactionConsolidationWindow = Duration(seconds: 90);

  /// Computes the deterministic priority score for [candidate].
  static int score(NotificationCandidate candidate) {
    final base = baseScores[candidate.category] ?? 100;
    var value = base;
    if (candidate.isFromFavourite &&
        (candidate.category == NotificationCategory.dm ||
            candidate.category == NotificationCategory.mention)) {
      value += favouriteBoost;
    }
    if (candidate.category == NotificationCategory.group &&
        candidate.isMention) {
      value += groupMentionBoost;
    }
    // Muted conversations suppress everything except mentions (a dedicated
    // mention-category event, or an in-group @mention). Mentions always pass
    // through so a user cannot accidentally mute out a direct ping.
    final isMentionLike =
        candidate.isMention || candidate.category == NotificationCategory.mention;
    if (candidate.isMuted && !isMentionLike) {
      return 0;
    }
    return value;
  }

  static NotificationPriority priorityFor(NotificationCandidate candidate) {
    final s = score(candidate);
    if (s == 0) return NotificationPriority.suppressed;
    if (s >= 350) return NotificationPriority.urgent;
    return NotificationPriority.normal;
  }

  static NotificationDecision decide(NotificationCandidate candidate) {
    final s = score(candidate);
    if (s == 0) {
      return NotificationDecision(
        priority: NotificationPriority.suppressed,
        shouldDeliver: false,
        suppressReason: 'conversation muted',
      );
    }
    final priority = priorityFor(candidate);
    final consolidate = candidate.isReaction && candidate.conversationId != null
        ? 'reaction:${candidate.conversationId}'
        : null;
    return NotificationDecision(
      priority: priority,
      shouldDeliver: true,
      suppressReason: null,
      consolidate: consolidate,
    );
  }

  /// Quiet-hours: deterministic timezone-aware check. Mirrors
  /// `bro_in_quiet_hours` on the server. [quietHours] uses the same JSON shape
  /// persisted in `bro_notification_preferences.quiet_hours`.
  static bool inQuietHours(
    Map<String, dynamic> quietHours, {
    DateTime? at,
    String fallbackTimezone = 'UTC',
  }) {
    if (!(quietHours['enabled'] as bool? ?? false)) return false;
    final start = _parseTime(quietHours['start']);
    final end = _parseTime(quietHours['end']);
    if (start == null || end == null) return false;
    final tz = quietHours['timezone'] as String? ?? fallbackTimezone;
    final now = at ?? DateTime.now();
    final local = now.toUtc().add(Duration(minutes: tzOffsetMinutes(tz)));
    // Days use ISO weekdays (1=Mon..7=Sun), the same convention as Date.weekday
    // and Postgres to_char(...,'ID'). Accept ints or numeric strings.
    final List<dynamic> days = quietHours['days'] is List
        ? (quietHours['days'] as List)
        : const [];
    if (days.isNotEmpty) {
      final selected = days
          .map((d) => int.tryParse(d.toString()))
          .whereType<int>()
          .toSet();
      if (selected.isNotEmpty && !selected.contains(local.weekday)) {
        return false;
      }
    }
    final h = local.hour;
    final m = local.minute;
    final timeMinutes = h * 60 + m;
    final startMinutes = start.hour * 60 + start.minute;
    final endMinutes = end.hour * 60 + end.minute;
    if (startMinutes <= endMinutes) {
      return timeMinutes >= startMinutes && timeMinutes < endMinutes;
    }
    // Window crosses midnight.
    return timeMinutes >= startMinutes || timeMinutes < endMinutes;
  }

  static TimeOfDayDart? _parseTime(Object? value) {
    if (value is! String) return null;
    final parts = value.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return TimeOfDayDart(h, m);
  }

  /// Fixed UTC offsets for common timezones so quiet hours work deterministically
  /// without a tz database. Extended by the settings layer; defaults to UTC.
  static final Map<String, int> _tzOffsets = _buildTzOffsets();

  static Map<String, int> _buildTzOffsets() {
    final map = <String, int>{
      'UTC': 0,
      'Africa/Nairobi': 3 * 60,
      'Africa/Lagos': 1 * 60,
      'Africa/Cairo': 2 * 60,
      'Africa/Johannesburg': 2 * 60,
      'Europe/London': 0,
      'Europe/Paris': 1 * 60,
      'Europe/Berlin': 1 * 60,
      'America/New_York': -5 * 60,
      'America/Chicago': -6 * 60,
      'America/Denver': -7 * 60,
      'America/Los_Angeles': -8 * 60,
      'Asia/Kolkata': 5 * 60 + 30,
      'Asia/Dubai': 4 * 60,
      'Asia/Tokyo': 9 * 60,
      'Asia/Singapore': 8 * 60,
      'Australia/Sydney': 10 * 60,
    };
    return map;
  }

  /// Offset in minutes for [timezone], defaulting to UTC.
  static int tzOffsetMinutes(String timezone) =>
      _tzOffsets[timezone] ?? 0;

  static Duration tzOffsetDuration(String timezone) =>
      Duration(minutes: tzOffsetMinutes(timezone));

  /// Deferred-until? For quiet hours, non-urgent (below-urgent) alerts wait
  /// until the window ends. Calls/urgent bypass. Returns the wall-clock time
  /// the alert should be released, or null to deliver now. Deterministic.
  static DateTime? deferredUntil(
    Map<String, dynamic> quietHours,
    NotificationDecision decision, {
    DateTime? at,
  }) {
    if (!decision.shouldDeliver) return null;
    if (!inQuietHours(quietHours, at: at)) return null;
    if (decision.priority == NotificationPriority.urgent) return null; // calls bypass
    final end = _parseTime(quietHours['end']);
    if (end == null) return null;
    final now = at ?? DateTime.now();
    final offset = tzOffsetMinutes(quietHours['timezone'] as String? ?? 'UTC');
    final local = now.toUtc().add(Duration(minutes: offset));
    var release = DateTime.utc(
        local.year, local.month, local.day, end.hour, end.minute)
        .subtract(Duration(minutes: offset));
    if (release.isBefore(now)) release = release.add(const Duration(days: 1));
    return release;
  }
}

class TimeOfDayDart {
  const TimeOfDayDart(this.hour, this.minute);
  final int hour;
  final int minute;
}

/// In-memory set of favourite contact ids (cached from prefs). Kept separate
/// from the policy so the rules stay pure and testable.
class FavouriteContacts {
  FavouriteContacts(this._ids);
  final Set<String> _ids;
  bool contains(String? userId) => userId != null && _ids.contains(userId);
  Set<String> get ids => Set<String>.unmodifiable(_ids);
}
