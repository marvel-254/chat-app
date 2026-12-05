import 'package:flutter_test/flutter_test.dart';
import 'package:bro_chat/models/music_track.dart';
import 'package:bro_chat/services/providers/music_repository.dart';

MusicTrack _track(String id) => MusicTrack(
      id: id,
      title: 'Title $id',
      artistName: 'Artist',
    );

void main() {
  group('SortOption', () {
    test('enum values include all expected sort modes', () {
      expect(
        SortOption.values,
        containsAll(<SortOption>[
          SortOption.relevance,
          SortOption.newest,
          SortOption.oldest,
          SortOption.titleAz,
          SortOption.titleZA,
          SortOption.artistAz,
          SortOption.playsDesc,
          SortOption.durationDesc,
        ]),
      );
    });

    test('has a name for each sort mode', () {
      for (final option in SortOption.values) {
        expect(option.name, isNotEmpty);
      }
    });
  });

  group('FilterOption', () {
    test('enum values include all expected filter modes', () {
      expect(
        FilterOption.values,
        containsAll(<FilterOption>[
          FilterOption.all,
          FilterOption.byProvider,
          FilterOption.byGenre,
          FilterOption.byPreviewOnly,
          FilterOption.byExplicit,
        ]),
      );
    });
  });

  group('Pagination', () {
    test('defaults to first page with no more results', () {
      const page = Pagination();
      expect(page.limit, 20);
      expect(page.offset, 0);
      expect(page.hasMore, false);
    });

    test('can specify cursor and page size', () {
      const page = Pagination(limit: 50, offset: 100, hasMore: true);
      expect(page.limit, 50);
      expect(page.offset, 100);
      expect(page.hasMore, true);
    });
  });

  group('MusicTrack playback order persistence', () {
    test('tracks have stable identity across reordering', () {
      final a = _track('a');
      final b = _track('b');
      final c = _track('c');
      // Reordered list must preserve the same track instances by identity.
      final reordered = <MusicTrack>[c, a, b];
      expect(reordered.map((t) => t.id), ['c', 'a', 'b']);
      expect(reordered.contains(a), isTrue);
      expect(reordered.contains(b), isTrue);
      expect(reordered.contains(c), isTrue);
    });

    test('sorting by title puts tracks in expected order', () {
      final tracks = [_track('zebra'), _track('apple'), _track('mango')]
        ..sort((x, y) => x.title.compareTo(y.title));
      expect(tracks.map((t) => t.id), ['apple', 'mango', 'zebra']);
    });
  });
}
