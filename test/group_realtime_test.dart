import 'package:bro_chat/services/group_realtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a burst of group events produces one refresh', (tester) async {
    final realtime = GroupRealtime(
      debounce: const Duration(milliseconds: 200),
    );
    var refreshes = 0;
    realtime.schedule(() => refreshes++);
    await tester.pump(const Duration(milliseconds: 100));
    realtime.schedule(() => refreshes++);
    await tester.pump(const Duration(milliseconds: 100));
    expect(refreshes, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(refreshes, 1);
    expect(realtime.isPending, isFalse);
  });

  testWidgets('cancel drops a scheduled group refresh', (tester) async {
    final realtime = GroupRealtime(
      debounce: const Duration(milliseconds: 200),
    );
    var refreshes = 0;
    realtime.schedule(() => refreshes++);
    realtime.cancel();
    await tester.pump(const Duration(milliseconds: 300));
    expect(refreshes, 0);
  });
}
