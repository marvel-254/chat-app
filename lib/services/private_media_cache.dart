/// Returns a stable, account-scoped cache key for a private Storage object.
///
/// Signed URLs contain short-lived credentials and must not be used as the
/// identity of a cached image. The account, bucket, object path, and variant
/// identify the bytes without granting one account another account's cache.
/// Remote/legacy URLs return null so their existing public-URL behavior stays
/// unchanged.
String? privateMediaCacheKey({
  required String? accountId,
  required String bucket,
  required String objectPath,
  required String variant,
}) {
  if (accountId == null ||
      accountId.trim().isEmpty ||
      objectPath.trim().isEmpty ||
      objectPath.startsWith('http://') ||
      objectPath.startsWith('https://') ||
      RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(objectPath)) {
    return null;
  }
  return 'private-v1|$accountId|$bucket|$objectPath|$variant';
}
