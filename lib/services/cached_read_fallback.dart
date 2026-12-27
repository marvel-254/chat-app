import 'dart:async';

/// Helpers for keeping the last account-scoped value visible when a cloud
/// read fails. An empty cached list is a valid value; only `null` means that
/// no cache exists.
class CachedReadFallback {
  const CachedReadFallback._();

  /// Loads and emits a cached list when it is still available to the active
  /// account. Returns whether a value was emitted.
  ///
  /// The [isActive] check is made both before and after the asynchronous read
  /// so an account switch cannot publish the previous account's cache.
  static Future<bool> emit<T>({
    required Future<List<T>?> Function() load,
    required void Function(List<T> cached) onCached,
    required bool Function() isActive,
  }) async {
    if (!isActive()) return false;
    try {
      final cached = await load();
      if (cached == null || !isActive()) return false;
      onCached(cached);
      return true;
    } catch (_) {
      return false;
    }
  }
}
