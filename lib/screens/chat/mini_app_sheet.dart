import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/mini_app.dart';
import '../../services/archive_catalog.dart';
import '../../services/supabase.dart';
import 'mini_app_player_web.dart' if (dart.library.io) 'mini_app_player_mobile.dart';

/// Base URL where the hosted HTML5 mini-apps are served (#240). Override with
/// `--dart-define=MINI_APP_BASE_URL=...` when deploying the game hosting.
const String kMiniAppBaseUrl = String.fromEnvironment(
  'MINI_APP_BASE_URL',
  defaultValue: 'https://marvel-254.github.io/chat-app/mini-apps',
);

Uri _gameUrl(String gameId) => kIsWeb
    ? Uri.parse('assets/games/$gameId/index.html')
    : Uri.parse('$kMiniAppBaseUrl/$gameId/index.html');

/// Full-screen runner for a turn-based game session (#241).
class GameSessionSheet extends StatefulWidget {
  const GameSessionSheet({super.key, required this.session});

  final GameSession session;

  @override
  State<GameSessionSheet> createState() => _GameSessionSheetState();
}

class _GameSessionSheetState extends State<GameSessionSheet> {
  late GameSession _session = widget.session;
  bool _submitting = false;

  String get _me => Supa.currentUser?.id ?? '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final finished = _session.isFinished;
    final myTurn = _session.isTurnOf(_me);
    final isPlayer1 = _session.player1Id == _me;
    final isPlayer2 = _session.player2Id == _me;
    final gameTitle = gameTitleFor(_session.gameId) ?? _session.gameId;

    if (finished) {
      return _Scaffold(
        title: '$gameTitle — results',
        child: _resultView(context, theme),
      );
    }
    if (_session.isWaiting) {
      if (isPlayer1) {
        return _Scaffold(
          title: '$gameTitle — waiting',
          child: _waitingForOpponent(context, theme),
        );
      }
      if (_session.player2Id == null) {
        return _Scaffold(
          title: '$gameTitle',
          child: _joinView(context, theme),
        );
      }
      return _Scaffold(
        title: '$gameTitle',
        child: _center(
          context,
          'This game is full.',
          onAction: Navigator.of(context).pop,
        ),
      );
    }
    if (myTurn) {
      return _Scaffold(
        title: '$gameTitle — your turn',
        child: _gameView(context, theme),
      );
    }
    final opponent = _session.opponentOf(_me) ?? '?';
    return _Scaffold(
      title: '$gameTitle',
      child: _center(
        context,
        'Waiting for $opponent to play.',
        onAction: null,
      ),
    );
  }

  Widget _gameView(BuildContext context, ThemeData theme) {
    return Column(
      children: [
        Expanded(
          child: miniAppGamePlayer(
            url: _gameUrl(_session.gameId),
            onFinished: _onTurnFinished,
            onExit: () => Navigator.of(context).pop(),
          ),
        ),
        if (_submitting)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }

  void _onTurnFinished(int? score) {
    if (score == null) return;
    _submitTurn(score);
  }

  Future<void> _submitTurn(int score) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await Supa.submitGameTurn(_session.id, score);
      if (!mounted) return;
      Navigator.of(context).pop(); // the chat card updates via Realtime
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not submit turn: $e')),
      );
    }
  }

  Widget _resultView(BuildContext context, ThemeData theme) {
    final winner = _session.winnerId;
    final me = _me;
    final String line;
    if (winner == null) {
      line = "It's a draw.";
    } else if (winner == me) {
      line = 'You won!';
    } else {
      line = 'Opponent won.';
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(line, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'Player 1: ${_session.player1Score}   Player 2: ${_session.player2Score}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _rematch,
            child: const Text('Rematch'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _rematch() async {
    final newSession = await Supa.createGameSession(
      chatId: _session.chatId,
      gameId: _session.gameId,
    );
    if (!mounted) return;
    Navigator.of(context).pop(newSession); // open the new challenge sheet
  }

  Widget _waitingForOpponent(BuildContext context, ThemeData theme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.hourglass_empty, size: 48),
          const SizedBox(height: 12),
          Text('Waiting for an opponent to join.', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('Session ${_session.id}',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () {
              // Share the session id so someone can join.
              // (Wire to a share plugin if desired.)
            },
            icon: const Icon(Icons.link),
            label: const Text('Copy invite'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _joinView(BuildContext context, ThemeData theme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.playlist_add, size: 48),
          const SizedBox(height: 12),
          Text('Join this game?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _join,
            child: const Text('Join'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _join() async {
    try {
      await Supa.joinGameSession(_session.id);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not join: $e')));
    }
  }

  Widget _center(
    BuildContext context,
    String message, {
    VoidCallback? onAction,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: Theme.of(context).textTheme.titleMedium),
          if (onAction != null) ...[
            const SizedBox(height: 16),
            FilledButton(onPressed: onAction, child: const Text('OK')),
          ],
        ],
      ),
    );
  }
}

/// Full-screen runner for a watch party (#242).
class WatchSessionSheet extends StatefulWidget {
  const WatchSessionSheet({super.key, required this.session});

  final WatchSession session;

  @override
  State<WatchSessionSheet> createState() => _WatchSessionSheetState();
}

class _WatchSessionSheetState extends State<WatchSessionSheet> {
  late Future<ArchiveMedia> _media = ArchiveCatalog.resolve(widget.session.mediaId);
  bool _syncing = false;

  String get _me => Supa.currentUser?.id ?? '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHost = widget.session.hostUserId == _me;
    return _Scaffold(
      title: widget.session.title,
      child: Column(
        children: [
          Expanded(
            child: FutureBuilder<ArchiveMedia>(
              future: _media,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Could not load the movie:\n${snap.error}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final media = snap.data;
                if (media == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return miniAppWatchPlayer(
                  mediaUrl: Uri.parse(media.mediaUrl),
                  onExit: () => Navigator.of(context).pop(),
                );
              },
            ),
          ),
          _syncPanel(context, theme, isHost),
        ],
      ),
    );
  }

  Widget _syncPanel(
    BuildContext context,
    ThemeData theme,
    bool isHost,
  ) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Text(
            'Host: ${_short(widget.session.hostUserId)}  •  '
            '${widget.session.isPlaying ? 'Playing' : 'Paused'} at '
            '${(widget.session.playbackPosition / 60).toStringAsFixed(1)} min',
            style: theme.textTheme.bodySmall,
          ),
          if (isHost) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: _syncing ? null : () => _setPlayback(true),
                  icon: const Icon(Icons.play_arrow),
                  tooltip: 'Play',
                ),
                IconButton(
                  onPressed: _syncing ? null : () => _setPlayback(false),
                  icon: const Icon(Icons.pause),
                  tooltip: 'Pause',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _setPlayback(bool isPlaying) async {
    setState(() => _syncing = true);
    try {
      await Supa.setWatchPlayback(
        widget.session.id,
        widget.session.playbackPosition,
        isPlaying,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not sync: $e')));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  String _short(String id) => id.length <= 8 ? id : '${id.substring(0, 8)}…';
}

class _Scaffold extends StatelessWidget {
  const _Scaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: child,
    );
  }
}

/// Opens the game runner for [session].
void openGameSessionSheet(BuildContext context, GameSession session) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => GameSessionSheet(session: session)),
  );
}

/// Opens the watch-party runner for [session].
void openWatchSessionSheet(BuildContext context, WatchSession session) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => WatchSessionSheet(session: session)),
  );
}