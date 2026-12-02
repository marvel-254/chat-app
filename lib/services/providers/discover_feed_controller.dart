import 'package:flutter/foundation.dart';

import '../../models/discover_video.dart';
import 'discover_repository.dart';

/// Owns the Discover feed: one topic at a time, paged results, de-duplicated
/// video ids, and a generation counter so a slow response can never replace a
/// newer topic's results.
class DiscoverFeedController extends ChangeNotifier {
  DiscoverFeedController({DiscoverRepository? repository, this.pageSize = 10})
      : _repository = repository ?? DiscoverRepository();

  static const List<String> topics = [
    'entertainment',
    'music',
    'comedy',
    'technology',
    'gaming',
    'education',
    'sports',
    'news',
    'kenyan',
  ];

  static const Map<String, String> _queries = {
    'entertainment': 'entertainment highlights',
    'music': 'music videos',
    'comedy': 'funny comedy',
    'technology': 'technology news',
    'gaming': 'gaming gameplay',
    'education': 'learning education',
    'sports': 'sports highlights',
    'news': 'news today',
    'kenyan': 'Kenya African',
  };

  final DiscoverRepository _repository;
  final int pageSize;
  final List<DiscoverVideo> _videos = [];
  final Set<String> _hidden = <String>{};

  String _topic = topics.first;
  String? _pageToken;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  int _generation = 0;

  List<DiscoverVideo> get videos => List.unmodifiable(_videos);
  String get topic => _topic;
  bool get isLoading => _loading;
  bool get isLoadingMore => _loadingMore;
  String? get error => _error;
  bool get hasMore => _pageToken != null;

  /// Chip label for a topic. The default mix reads as "For you".
  static String labelFor(String topic) => topic == topics.first
      ? 'For you'
      : topic[0].toUpperCase() + topic.substring(1);

  /// Loads the first page for [topic], or reloads the current topic.
  Future<void> load({String? topic}) async {
    final nextTopic = topic ?? _topic;
    final generation = ++_generation;
    _topic = nextTopic;
    _videos.clear();
    _pageToken = null;
    _error = null;
    _loading = true;
    notifyListeners();

    try {
      final page = await _repository.search(
        query: _queries[nextTopic] ?? nextTopic,
        maxResults: pageSize,
        category: nextTopic,
      );
      if (generation != _generation) return;
      _append(page.videos);
      _pageToken = page.nextPageToken;
    } catch (e) {
      if (generation != _generation) return;
      _error = 'Could not load videos.';
      debugPrint('Discover feed load failed: $e');
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Appends the next page for the active topic.
  Future<void> loadMore() async {
    if (_loading || _loadingMore || _pageToken == null) return;
    final generation = _generation;
    final token = _pageToken;
    if (token == null) return;
    _loadingMore = true;
    notifyListeners();

    try {
      final page = await _repository.search(
        query: _queries[_topic] ?? _topic,
        pageToken: token,
        maxResults: pageSize,
        category: _topic,
      );
      if (generation != _generation) return;
      _append(page.videos);
      _pageToken = page.nextPageToken;
    } catch (e) {
      if (generation == _generation) {
        _pageToken = null;
        debugPrint('Discover pagination failed: $e');
      }
    } finally {
      if (generation == _generation) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  /// Puts a video (for example a search result) at the top of the feed.
  void open(DiscoverVideo video) {
    _hidden.remove(video.videoId);
    _videos.removeWhere((item) => item.videoId == video.videoId);
    _videos.insert(0, video);
    notifyListeners();
  }

  /// Hides a video for this session and records the choice in the UI.
  void hide(DiscoverVideo video) {
    _hidden.add(video.videoId);
    _videos.removeWhere((item) => item.videoId == video.videoId);
    notifyListeners();
  }

  void _append(List<DiscoverVideo> incoming) {
    final seen = _videos.map((video) => video.videoId).toSet();
    for (final video in incoming) {
      if (video.videoId.isEmpty || _hidden.contains(video.videoId)) continue;
      if (seen.add(video.videoId)) _videos.add(video);
    }
  }
}
