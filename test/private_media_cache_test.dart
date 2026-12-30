import 'package:bro_chat/services/private_media_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String key({
    String? account = 'alice',
    String bucket = 'post-media',
    String path = 'alice/photo.jpg',
    String variant = 'thumb',
  }) => privateMediaCacheKey(
        accountId: account,
        bucket: bucket,
        objectPath: path,
        variant: variant,
      )!;

  test('the key is stable without embedding a signed URL token', () {
    final first = key();
    expect(first, key());
    expect(first, isNot(contains('token')));
    expect(first, isNot(contains('signature')));
  });

  test('accounts, buckets, and thumbnail/full variants are isolated', () {
    expect(key(), isNot(key(account: 'bob')));
    expect(key(), isNot(key(bucket: 'status-media')));
    expect(key(), isNot(key(variant: 'full')));
  });

  test('missing accounts and legacy remote URLs keep legacy behavior', () {
    expect(
      privateMediaCacheKey(
        accountId: null,
        bucket: 'post-media',
        objectPath: 'alice/photo.jpg',
        variant: 'thumb',
      ),
      isNull,
    );
    for (final path in [
      'https://example.com/private.jpg?token=secret',
      'http://example.com/private.jpg',
      'supabase://private.jpg',
      '',
    ]) {
      expect(
        privateMediaCacheKey(
          accountId: 'alice',
          bucket: 'status-media',
          objectPath: path,
          variant: 'full',
        ),
        isNull,
        reason: path,
      );
    }
  });
}
