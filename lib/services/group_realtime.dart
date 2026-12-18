import 'dart:async';

/// Collapses a burst of Realtime events into a single refresh.
class GroupRealtime {
  GroupRealtime({this.debounce = const Duration(milliseconds: 350)});

  final Duration debounce;
  Timer? _timer;

  void schedule(void Function() refresh) {
    _timer?.cancel();
    _timer = Timer(debounce, refresh);
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  bool get isPending => _timer?.isActive ?? false;
}
