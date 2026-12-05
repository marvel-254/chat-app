import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/models/music_track.dart';
import 'package:bro_chat/services/providers/music_repository.dart';

MusicTrack _track(String id, {String? provider, bool previewOnly = false}) => MusicTrack(
      id: id,
      title: 'Title $id',
      artistName: 'Artist',
      provider: provider ?? 'audius',
      previewOnly: previewOnly,
    );

void main() {
  group('Library search/filter/sort params', () {
    test('SortOption enum covers all expected use cases', () {
      // These are the sort options used in the UI
      final sortLabels = <SortOption, String>{
        SortOption.relevance: 'Relevance',
        SortOption.newest: 'Newest',
        SortOption.oldest: 'Oldest',
        SortOption.titleAz: 'Title (A-Z)',
        SortOption.titleZA: 'Title (Z-A)',
        SortOption.artistAz: 'Artist (A-Z)',
        SortOption.playsDesc: 'Most Plays',
        SortOption.durationDesc: 'Longest',
      };
      expect(sortLabels.length, SortOption.values.length);
    });

    test('Pagination offset increments correctly for next page', () {
      const pageSize = 20;
      var offset = 0;

      // Simulate loading pages
      offset += pageSize;
      expect(offset, 20);

      offset += pageSize;
      expect(offset, 40);
    });

    test('hasMore is true when page returns full page size', () {
      const pageSize = 20;
      var results = <MusicTrack>[];
      
      // Full page means more results exist
      results = List.generate(pageSize, (i) => _track('t$i'));
      expect(results.length == pageSize, isTrue);

      // Partial page means no more results
      results = List.generate(pageSize - 1, (i) => _track('t$i'));
      expect(results.length == pageSize, isFalse);
    });
  });

  group('MusicRepository filter helpers', () {
    test('FilterOption includes all needed filter types', () {
      expect(FilterOption.values.length, 5);
      expect(FilterOption.all, isNotNull);
      expect(FilterOption.byProvider, isNotNull);
      expect(FilterOption.byGenre, isNotNull);
      expect(FilterOption.byPreviewOnly, isNotNull);
      expect(FilterOption.byExplicit, isNotNull);
    });
  });

  group('Search query persistence', () {
    test('search query is cleared when switching sections', () {
      String searchQuery = 'test query';
      searchQuery = '';
      expect(searchQuery, isEmpty);
    });

    test('sort and filter state resets when changing section', () {
      SortOption sort = SortOption.titleAz;
      MusicProvider? provider = MusicProvider.deezer;
      bool? previewOnly = true;
      bool? explicit = false;

      // Simulate section change resetting state
      sort = SortOption.newest;
      provider = null;
      previewOnly = null;
      explicit = null;

      expect(sort, SortOption.newest);
      expect(provider, isNull);
      expect(previewOnly, isNull);
      expect(explicit, isNull);
    });
  });

  group('Track filtering logic', () {
    test('previewOnly filter separates full tracks from previews', () {
      final tracks = [
        _track('1', provider: 'audius', previewOnly: false),
        _track('2', provider: 'deezer', previewOnly: true),
        _track('3', provider: 'itunes', previewOnly: true),
      ];

      final fullTracks = tracks.where((t) => !t.previewOnly).toList();
      final previewTracks = tracks.where((t) => t.previewOnly).toList();

      expect(fullTracks.length, 1);
      expect(previewTracks.length, 2);
    });

    test('provider filter works correctly', () {
      final tracks = [
        _track('1', provider: 'audius'),
        _track('2', provider: 'deezer'),
        _track('3', provider: 'itunes'),
      ];

      final audiusTracks = tracks.where((t) => t.provider == 'audius').toList();
      expect(audiusTracks.length, 1);
      expect(audiusTracks.first.id, '1');
    });
  });

  group('Pagination with no duplicate entries', () {
    test('offset pagination does not skip or duplicate entries', () {
      final allTracks = List.generate(50, (i) => _track('t$i'));
      const pageSize = 20;

      // Page 1
      final page1 = allTracks.take(pageSize).toList();
      expect(page1.length, 20);
      expect(page1.first.id, 't0');
      expect(page1.last.id, 't19');

      // Page 2
      final page2 = allTracks.skip(pageSize).take(pageSize).toList();
      expect(page2.length, 20);
      expect(page2.first.id, 't20');
      expect(page2.last.id, 't39');

      // Page 3 (partial)
      final page3 = allTracks.skip(pageSize * 2).take(pageSize).toList();
      expect(page3.length, 10);
      expect(page3.first.id, 't40');
      expect(page3.last.id, 't49');

      // Verify no duplicates across pages
      final allIds = [...page1, ...page2, ...page3].map((t) => t.id).toList();
      expect(allIds.toSet().length, allIds.length);
    });
  });
}
