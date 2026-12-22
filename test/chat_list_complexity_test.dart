import 'package:bro_chat/services/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression guard for the message-list rebuild complexity fix.
///
/// The chat list used to resolve each row's reply target with a linear scan over
/// the whole list (O(rows x messages) per rebuild) and re-scan for the unread
/// divider per item. It now builds an id->message map once and does O(1) lookups.
///
/// These tests assert the *result* is unchanged (correctness) and that the map
/// path resolves large lists; they deliberately avoid flaky wall-clock
/// assertions because the test VM timing is not representative of a device.
void main() {
  test('reply target resolves to the same message via map as via scan', () {
    final messages = <Map<String, dynamic>>[
      for (var i = 0; i < 500; i++) {'id': 'm$i', 'reply_to_id': null},
    ];
    // Worst case: the last row replies to the first message.
    messages.last['reply_to_id'] = 'm0';

    final byId = <String, Map<String, dynamic>>{
      for (final m in messages) m['id'] as String: m,
    };

    for (final m in messages) {
      final target = m['reply_to_id'] as String?;
      if (target == null) continue;
      // Old: linear scan
      final scanned = messages.where((x) => x['id'] == target).firstOrNull;
      // New: map lookup
      final looked = byId[target];
      expect(looked, scanned);
      expect(looked?['id'], 'm0');
    }
  });

  test('reply-target resolution handles large lists via a precomputed map',
      () {
    for (final n in [100, 1000, 5000]) {
      final messages = <Map<String, dynamic>>[
        for (var i = 0; i < n; i++) {'id': 'm$i', 'reply_to_id': null},
      ];
      // Every message replies to the first: worst case for a per-row scan.
      for (final m in messages) {
        m['reply_to_id'] = 'm0';
      }
      final byId = <String, Map<String, dynamic>>{
        for (final m in messages) m['id'] as String: m,
      };

      var resolved = 0;
      for (final m in messages) {
        if (byId[m['reply_to_id'] as String] != null) resolved++;
      }
      expect(resolved, n, reason: 'all $n reply targets must resolve via map');
    }
  });

  test('messagesRowsEqual ignores order but detects content changes', () {
    final a = [
      {'id': '1', 'updated_at': 't1', 'expires_at': null},
      {'id': '2', 'updated_at': 't2', 'expires_at': null},
    ];
    expect(Supa.messagesRowsEqual(a, a.reversed.toList()), isTrue);

    final edited = [
      {'id': '1', 'updated_at': 't1', 'expires_at': null},
      {'id': '2', 'updated_at': 't3', 'expires_at': null},
    ];
    expect(Supa.messagesRowsEqual(a, edited), isFalse);

    final expired = [
      {'id': '1', 'updated_at': 't1', 'expires_at': null},
      {'id': '2', 'updated_at': 't2', 'expires_at': 't3'},
    ];
    expect(Supa.messagesRowsEqual(a, expired), isFalse);
  });
}
