import 'package:bro_chat/services/posts_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('manifest round-trips through JSON', () {
    const manifest = PostsDraftManifest(
      caption: 'Weekend photos',
      visibility: 'followers',
      imageDescription: 'Sunset over the hills',
      blobIds: ['blob1', 'blob2'],
      names: ['a.jpg', 'b.png'],
      savedAt: '2026-12-22T10:00:00.000Z',
    );
    final decoded = PostsDraftStore.decodeManifest(
        PostsDraftStore.encodeManifest(manifest));
    expect(decoded, isNotNull);
    expect(decoded!.caption, 'Weekend photos');
    expect(decoded.visibility, 'followers');
    expect(decoded.imageDescription, 'Sunset over the hills');
    expect(decoded.blobIds, ['blob1', 'blob2']);
    expect(decoded.names, ['a.jpg', 'b.png']);
  });

  test('malformed JSON returns null', () {
    expect(PostsDraftStore.decodeManifest('not-json'), isNull);
    expect(PostsDraftStore.decodeManifest('[]'), isNull);
  });

  test('missing optional fields use safe defaults', () {
    final decoded = PostsDraftStore.decodeManifest('{}');
    expect(decoded, isNotNull);
    expect(decoded!.caption, isEmpty);
    expect(decoded.visibility, 'everyone');
    expect(decoded.blobIds, isEmpty);
  });
}
