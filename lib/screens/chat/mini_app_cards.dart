import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/mini_app.dart';
import '../../services/archive_catalog.dart';
import '../../services/supabase.dart';
import 'mini_app_sheet.dart';

/// In-chat card for a game challenge (#241).
class GameChallengeCard extends StatefulWidget {
  const GameChallengeCard({super.key, required this.content});

  final GameChallengeContent content;

  @override
  State<GameChallengeCard> createState() => _GameChallengeCardState();
}

class _GameChallengeCardState extends State<GameChallengeCard> {
  GameSession? _session;
  Object? _error;
  RealtimeChannel? _channel;
  String get _me => Supa.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    _load();
    _subscribe();
  }

  Future<void> _load() async {
    try {
      final session = await Supa.getGameSession(widget.content.sessionId);
      if (!mounted) return;
      setState(() => _session = session);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  void _subscribe() {
    _channel = Supa.client
        .channel('game_${widget.content.sessionId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'game_sessions',
          callback: (payload) {
            final record = payload.newRecord;
            if (record == null) return;
            if (record['id'] != widget.content.sessionId) return;
            setState(() => _session = GameSession.fromJson(record));
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    super.dispose();
  }

  Future<void> _join() async {
    try {
      await Supa.joinGameSession(widget.content.sessionId);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  Future<void> _rematch() async {
    try {
      await Supa.createGameSession(
        chatId: _session!.chatId,
        gameId: _session!.gameId,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = widget.content;
    final session = _session;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sports_esports),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Game: ${_gameTitle(content.gameId)}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_error != null)
              Text('Could not load game: $_error',
                  style: TextStyle(color: theme.colorScheme.error))
            else if (session == null)
              const Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Loading game…'),
                ],
              )
            else
              _body(context, theme, session),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    ThemeData theme,
    GameSession session,
  ) {
    final me = _me;
    final isPlayer1 = session.player1Id == me;
    final opponent = session.opponentOf(me);

    final String status;
    if (session.isFinished) {
      status = session.winnerId == null
          ? 'Draw'
          : (session.winnerId == me ? 'You won' : 'Opponent won');
    } else if (session.isWaiting) {
      status = isPlayer1 ? 'Waiting for opponent to join' : 'Waiting to join';
    } else if (session.isTurnOf(me)) {
      status = 'Your turn';
    } else {
      status = 'Waiting for ${opponent ?? 'opponent'} to play';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(status, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        Text(
          'You ${session.scoreFor(me)} — ${opponent == null ? 0 : session.scoreFor(opponent)} Opponent',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (session.isWaiting && session.player2Id == null && !isPlayer1 && me.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _join, child: const Text('Join game')),
          )
        else if (session.isFinished)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: _rematch,
              child: const Text('Rematch'),
            ),
          )
        else if (session.isTurnOf(me))
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => openGameSessionSheet(context, session),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Play'),
            ),
          ),
      ],
    );
  }

  String _gameTitle(String gameId) => gameTitleFor(gameId) ?? gameId;
}

/// In-chat card for a watch party (#242).
class WatchPartyCard extends StatefulWidget {
  const WatchPartyCard({super.key, required this.content});

  final WatchPartyContent content;

  @override
  State<WatchPartyCard> createState() => _WatchPartyCardState();
}

class _WatchPartyCardState extends State<WatchPartyCard> {
  WatchSession? _session;
  Object? _error;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _load();
    _subscribe();
  }

  Future<void> _load() async {
    try {
      final session = await Supa.getWatchSession(widget.content.sessionId);
      if (!mounted) return;
      setState(() => _session = session);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  void _subscribe() {
    _channel = Supa.client
        .channel('watch_${widget.content.sessionId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'watch_sessions',
          callback: (payload) {
            final record = payload.newRecord;
            if (record == null) return;
            if (record['id'] != widget.content.sessionId) return;
            setState(() => _session = WatchSession.fromJson(record));
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = widget.content;
    final session = _session;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.movie),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    content.title,
                    style: theme.textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (_error != null)
              Text('Could not load watch party: $_error',
                  style: TextStyle(color: theme.colorScheme.error))
            else if (session == null)
              const Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Loading watch party…'),
                ],
              )
            else
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () => openWatchSessionSheet(context, session),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Watch together'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The Apps & Bots hub (#240/#241/#242): launch a game or start a watch party
/// in the current conversation.
Future<void> showAppsBotsHub(
  BuildContext context, {
  required String conversationId,
}) async {
  final games = MiniApp.games;
  final watch = MiniApp.watchParty;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Apps & Bots', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            for (final game in games)
              ListTile(
                leading: Icon(game.icon),
                title: Text(game.title),
                subtitle: Text(game.subtitle),
                onTap: () => _createGame(context, conversationId, game.gameId!),
              ),
            const Divider(),
            ListTile(
              leading: Icon(watch.icon),
              title: Text(watch.title),
              subtitle: Text(watch.subtitle),
              onTap: () => _pickMovie(context, conversationId),
            ),
            const SizedBox(height: 24),
          ],
        ),
      );
    },
  );
}

Future<void> _createGame(
  BuildContext context,
  String conversationId,
  String gameId,
) async {
  try {
    await Supa.createGameSession(chatId: conversationId, gameId: gameId);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Challenge sent — waiting for an opponent.')),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Could not start game: $e')));
  }
}

Future<void> _pickMovie(BuildContext context, String conversationId) async {
  final media = await showModalBottomSheet<ArchiveMedia>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _MoviePickerSheet(),
  );
  if (media == null || !context.mounted) return;
  await _createWatch(context, conversationId, media);
}

class _MoviePickerSheet extends StatefulWidget {
  const _MoviePickerSheet();

  @override
  State<_MoviePickerSheet> createState() => _MoviePickerSheetState();
}

class _MoviePickerSheetState extends State<_MoviePickerSheet> {
  final _qc = TextEditingController();
  List<ArchiveMedia> _results = [];
  bool _searching = false;

  @override
  void dispose() {
    _qc.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _qc.text.trim();
    if (query.isEmpty) return;
    setState(() => _searching = true);
    try {
      final found = await ArchiveCatalog.search(query);
      if (!mounted) return;
      setState(() {
        _results = found;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _searching = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Search failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Watch Party — pick a movie',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _qc,
                  decoration: const InputDecoration(
                    labelText: 'Search the Internet Archive',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _search(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _searching ? null : _search,
                child: const Text('Search'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_searching)
            const Center(child: CircularProgressIndicator())
          else if (_results.isEmpty)
            const Text('Search for a public-domain movie.')
          else
            ..._results.map(
              (media) => ListTile(
                leading: const Icon(Icons.movie),
                title: Text(media.title),
                subtitle: Text(media.identifier),
                onTap: () => Navigator.of(context).pop(media),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> _createWatch(
  BuildContext context,
  String conversationId,
  ArchiveMedia media,
) async {
  try {
    await Supa.createWatchSession(
      chatId: conversationId,
      mediaId: media.identifier,
      title: media.title,
      thumbnailUrl: media.thumbnailUrl,
    );
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Watch party started — invite the group.')),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Could not start: $e')));
  }
}
