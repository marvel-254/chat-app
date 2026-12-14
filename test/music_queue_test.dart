import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/models/music_track.dart';
import 'package:bro_chat/services/music/music_queue.dart';

MusicTrack _track(String id) => MusicTrack(
      id: id,
      title: id,
      artistName: 'Artist',
    );

String _pqid(String id) => 'audius:$id';

void main() {
  test('next walks the queue in order then stops', () {
    final queue = MusicQueue()
      ..setTracks([_track('a'), _track('b'), _track('c')]);
    expect(queue.current!.id, 'a');
    expect(queue.next()!.id, 'b');
    expect(queue.next()!.id, 'c');
    expect(queue.next(), isNull);
  });

  test('repeat all wraps and repeat one replays the current track', () {
    final queue = MusicQueue()
      ..setTracks([_track('a'), _track('b')])
      ..setRepeat(MusicRepeatMode.all);
    expect(queue.next()!.id, 'b');
    expect(queue.next()!.id, 'a');

    queue
      ..setRepeat(MusicRepeatMode.one)
      ..select(_pqid('b'));
    expect(queue.next()!.id, 'b');
    expect(queue.next()!.id, 'b');
  });

  test('shuffle never selects the current track', () {
    for (var seed = 0; seed < 50; seed++) {
      final queue = MusicQueue(random: Random(seed))
        ..setTracks([_track('a'), _track('b'), _track('c')], initialIndex: 1);
      queue.setShuffle(true);
      final selected = queue.next();
      expect(selected, isNotNull);
      expect(selected!.id, isNot('b'));
    }
  });

  test('play next inserts directly after the current track', () {
    final queue = MusicQueue()
      ..setTracks([_track('a'), _track('b')])
      ..select(_pqid('a'));
    queue.addNext(_track('x'));
    expect(queue.upcoming.map((track) => track.id), ['x', 'b']);
  });

  test('previous walks back and stays at the first track', () {
    final queue = MusicQueue()
      ..setTracks([_track('a'), _track('b'), _track('c')], initialIndex: 2);
    expect(queue.previous()!.id, 'b');
    expect(queue.previous()!.id, 'a');
    expect(queue.previous()!.id, 'a');
  });
}
