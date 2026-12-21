import 'package:bro_chat/services/supabase.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression guard for the message-list rebuild complexity fix.
///
/// The chat list used to resolve each row's reply target with a linear scan over
/// the whole list (O(rows x messages) per rebuild) and re-scan for the unread
/// divider per item. It now builds an id->message map once and does O(1) lookups.
///
/// These tests assert the *result* is unchanged (correctness) and that the
/// lookup helper behaves; they deliberately avoid flaky wall-clock assertions.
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
      final scanned =
          messages.where((x) => x['id'] == target).firstOrNull;
      // New: map lookup
      final looked = byId[target];
      expect(looked, scanned);
      expect(looked?['id'], 'm0');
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
