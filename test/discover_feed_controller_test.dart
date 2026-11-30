import 'dart:async';

import 'package:bro_chat/models/discover_video.dart';
import 'package:bro_chat/services/providers/discover_feed_controller.dart';
import 'package:bro_chat/services/providers/discover_repository.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _video(String id) => {
  'videoId': id,
  'title': 'Video $id',
  'creatorName': 'Creator',
  'thumbnailUrl': 'https://example.test/$id.jpg',
  'publishedAt': '2026-11-01T00:00:00Z',
  'duration': 30,
  'viewCount': 1200,
  'likeCount': 12,
  'embeddable': true,
  'available': true,
};

Map<String, dynamic> _page(List<String> ids, {String? next}) => {
  'videos': ids.map(_video).toList(),
  'nextPageToken': next,
};

DiscoverFeedController _controller(
  Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) invoker,
) => DiscoverFeedController(
  repository: DiscoverRepository(invoker: invoker),
);

void main() {
  test('load fills the feed and drops duplicate ids', () async {
    final calls = <Map<String, dynamic>>[];
    final controller = _controller((_, body) async {
      calls.add(body);
      return _page(['a', 'b', 'a']);
    });

    await controller.load();

    expect(controller.videos.map((video) => video.videoId), ['a', 'b']);
    expect(controller.isLoading, isFalse);
    expect(calls.single['query'], isNotEmpty);
    expect(calls.single['category'], 'entertainment');

    controller.dispose();
  });

  test('loadMore forwards the next page token and appends new ids', () async {
    final bodies = <Map<String, dynamic>>[];
    var request = 0;
    final controller = _controller((_, body) async {
      bodies.add(body);
      request++;
      return request == 1 ? _page(['a'], next: 'token-1') : _page(['b']);
    });

    await controller.load();
    expect(controller.hasMore, isTrue);

    await controller.loadMore();

    expect(bodies.first['pageToken'], isNull);
    expect(bodies.last['pageToken'], 'token-1');
    expect(controller.videos.map((video) => video.videoId), ['a', 'b']);
    expect(controller.hasMore, isFalse);

    controller.dispose();
  });

  test('a stale topic response cannot replace the newest results', () async {
    final first = Completer<Map<String, dynamic>>();
    final second = Completer<Map<String, dynamic>>();
    var request = 0;
    final controller = _controller((_, __) {
      request++;
      return request == 1 ? first.future : second.future;
    });

    final oldLoad = controller.load(topic: 'music');
    final newLoad = controller.load(topic: 'gaming');

    second.complete(_page(['new']));
    await newLoad;
    first.complete(_page(['old']));
    await oldLoad;

    expect(controller.topic, 'gaming');
    expect(controller.videos.map((video) => video.videoId), ['new']);

    controller.dispose();
  });

  test('hide removes the video from the feed', () async {
    final controller = _controller((_, __) async => _page(['a', 'b']));
    await controller.load();

    controller.hide(controller.videos.first);

    expect(controller.videos.map((video) => video.videoId), ['b']);

    controller.dispose();
  });

  test('invalid or unplayable videos are filtered out', () async {
    final controller = _controller(
      (_, __) async => {
        'videos': [
          _video('good'),
          {..._video('no-embed'), 'embeddable': false},
          {..._video('long'), 'duration': 4000},
        ],
      },
    );

    await controller.load();

    expect(controller.videos.map((video) => video.videoId), ['good']);

    controller.dispose();
  });

  test('DiscoverVideo is a playable candidate only when embeddable', () {
    final video = DiscoverVideo.fromJson(_video('x'));
    expect(video.isPlayableCandidate, isTrue);
  });
}
