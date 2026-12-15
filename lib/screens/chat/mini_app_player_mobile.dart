// Mobile (Android/iOS) player for in-chat mini apps (#240 WebView runner).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Loads a game page in a native WebView and reports the score the page hands
/// back through `window.BroAppResult` once the run finishes.
Widget miniAppGamePlayer({
  required Uri url,
  required ValueChanged<int?> onFinished,
  required VoidCallback onExit,
}) =>
    _MobileGamePlayer(url: url, onFinished: onFinished, onExit: onExit);

/// Loads a movie URL in a native WebView.
Widget miniAppWatchPlayer({
  required Uri mediaUrl,
  required VoidCallback onExit,
}) =>
    _MobileWatchPlayer(mediaUrl: mediaUrl, onExit: onExit);

class _MobileGamePlayer extends StatefulWidget {
  const _MobileGamePlayer({
    required this.url,
    required this.onFinished,
    required this.onExit,
  });

  final Uri url;
  final ValueChanged<int?> onFinished;
  final VoidCallback onExit;

  @override
  State<_MobileGamePlayer> createState() => _MobileGamePlayerState();
}

class _MobileGamePlayerState extends State<_MobileGamePlayer> {
  late final WebViewController _controller;
  Timer? _timer;
  int? _reported;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) => _check(),
        onWebResourceError: (_) {},
      ))
      ..loadRequest(widget.url);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  Future<void> _check() async {
    if (_done) return;
    try {
      final result = await _controller
          .runJavaScriptReturningResult('window.BroAppResult ?? null');
      if (result is Map && result['score'] is num) {
        final score = (result['score'] as num).toInt();
        if (score != _reported) {
          _reported = score;
          _done = true;
          _timer?.cancel();
          widget.onFinished(score);
        }
      }
    } catch (_) {
      // WebView not ready yet; the next tick retries.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: WebViewWidget(controller: _controller)),
        TextButton.icon(
          onPressed: widget.onExit,
          icon: const Icon(Icons.close),
          label: const Text('Leave game'),
        ),
      ],
    );
  }
}

class _MobileWatchPlayer extends StatefulWidget {
  const _MobileWatchPlayer({required this.mediaUrl, required this.onExit});

  final Uri mediaUrl;
  final VoidCallback onExit;

  @override
  State<_MobileWatchPlayer> createState() => _MobileWatchPlayerState();
}

class _MobileWatchPlayerState extends State<_MobileWatchPlayer> {
  late final WebViewController _controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(NavigationDelegate(onWebResourceError: (_) {}))
    ..loadRequest(widget.mediaUrl);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: WebViewWidget(controller: _controller)),
        TextButton.icon(
          onPressed: widget.onExit,
          icon: const Icon(Icons.close),
          label: const Text('Leave watch party'),
        ),
      ],
    );
  }
}