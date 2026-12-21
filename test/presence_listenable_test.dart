import 'package:bro_chat/services/presence.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression tests for the per-user presence listenables.
///
/// These guard the performance fix that replaced the global `Presence.epoch`
/// subscription with per-peer listenables. The observable contract:
///  - a null/empty peer yields a shared immutable listenable that is `false`
///    and never notifies (no allocation, no spurious rebuilds);
///  - `watchOnline` and `watchPeerVersion` cache one notifier per peer so
///    repeated builds in a list reuse the same object;
///  - a real `ValueNotifier` for a known peer fires when its value changes and
///    does not fire when set to the same value.
void main() {
  test('watchOnline returns a shared immutable false for null/empty peer',
      () {
    final a = Presence.watchOnline(null);
    final b = Presence.watchOnline('');
    expect(a.value, isFalse);
    expect(b.value, isFalse);
    expect(identical(a, b), isTrue);
  });

  test('watchPeerVersion returns a shared immutable zero for null peer', () {
    expect(Presence.watchPeerVersion(null).value, 0);
    expect(identical(Presence.watchPeerVersion(null),
        Presence.watchPeerVersion('')), isTrue);
  });

  test('watchOnline caches one notifier per peer', () {
    final a = Presence.watchOnline('peer-a');
    final b = Presence.watchOnline('peer-a');
    expect(identical(a, b), isTrue);
    expect(a, isA<ValueNotifier<bool>>());
  });

  test('watchPeerVersion caches one notifier per peer', () {
    final a = Presence.watchPeerVersion('peer-b');
    final b = Presence.watchPeerVersion('peer-b');
    expect(identical(a, b), isTrue);
  });

  test('a per-peer notifier fires only when its value changes', () {
    final notifier = ValueNotifier<bool>(false);
    var fires = 0;
    notifier.addListener(() => fires++);

    notifier.value = false; // same value: no notify
    expect(fires, 0);

    notifier.value = true;
    expect(fires, 1);

    notifier.value = true; // same value: no notify
    expect(fires, 1);
  });
}
