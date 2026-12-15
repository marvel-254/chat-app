// Web (Flutter web / GitHub Pages) player for in-chat mini apps.
//
// Uses an inline iframe. On web the game reports its final score into a field
// the player submits, and the movie streams in the iframe. Native webview
// handling lives in mini_app_player_mobile.dart (selected by conditional
// import in mini_app_sheet.dart).
import 'dart:html' as html;
import 'package:flutter/material.dart';

Widget miniAppGamePlayer({
  required Uri url,
  required ValueChanged<int?> onFinished,
  required VoidCallback onExit,
}) =>
    _WebGamePlayer(url: url, onFinished: onFinished, onExit: onExit);

Widget miniAppWatchPlayer({
  required Uri mediaUrl,
  required VoidCallback onExit,
}) =>
    _WebWatchPlayer(mediaUrl: mediaUrl, onExit: onExit);

class _WebGamePlayer extends StatefulWidget {
  const _WebGamePlayer({
    required this.url,
    required this.onFinished,
    required this.onExit,
  });

  final Uri url;
  final ValueChanged<int?> onFinished;
  final VoidCallback onExit;

  @override
  State<_WebGamePlayer> createState() => _WebGamePlayerState();
}

class _WebGamePlayerState extends State<_WebGamePlayer> {
  final _score = TextEditingController();

  @override
  void dispose() {
    _score.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: HtmlElementView.fromTagName(
            tagName: 'iframe',
            onElementCreated: (el) {
              (el as html.IFrameElement)
                ..src = widget.url.toString()
                ..style.border = 'none'
                ..style.width = '100%'
                ..style.height = '100%';
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _score,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Your score this turn',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  final parsed = int.tryParse(_score.text.trim());
                  if (parsed == null) return;
                  widget.onFinished(parsed);
                },
                child: const Text('Submit turn'),
              ),
              IconButton(
                onPressed: widget.onExit,
                icon: const Icon(Icons.close),
                tooltip: 'Leave',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WebWatchPlayer extends StatefulWidget {
  const _WebWatchPlayer({required this.mediaUrl, required this.onExit});

  final Uri mediaUrl;
  final VoidCallback onExit;

  @override
  State<_WebWatchPlayer> createState() => _WebWatchPlayerState();
}

class _WebWatchPlayerState extends State<_WebWatchPlayer> {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: HtmlElementView.fromTagName(
            tagName: 'iframe',
            onElementCreated: (el) {
              (el as html.IFrameElement)
                ..src = widget.mediaUrl.toString()
                ..style.border = 'none'
                ..style.width = '100%'
                ..style.height = '100%';
            },
          ),
        ),
        TextButton.icon(
          onPressed: widget.onExit,
          icon: const Icon(Icons.close),
          label: const Text('Leave watch party'),
        ),
      ],
    );
  }
}