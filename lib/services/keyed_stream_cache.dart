import 'dart:async';

/// A small, dependency-free cache of live [StreamController]s keyed by [key].
///
/// [getOrCreate] builds a controller only when no live one exists for the key,
/// so every caller that asks for the same key receives the *same* underlying
/// stream. The cache is intentionally dumb about upstream semantics: whoever
/// builds the controller decides when it must be torn down, and calls
/// [remove] on final cancellation.
///
/// This is a pure value (no Supabase, no build side effects) so the
/// dedupe/teardown behavior can be unit-tested directly.
class KeyedStreamCache<K, V> {
  KeyedStreamCache({required this.build});

  /// Builds a fresh controller for [key]. Must return a controller the caller
  /// owns responsibility for cancelling.
  final V Function(K key) build;

  final Map<K, V> _store = <K, V>{};

  /// Returns the existing value for [key], or builds and stores one.
  V getOrCreate(K key, [V Function(K key)? buildOverride]) {
    final existing = _store[key];
    if (existing != null) return existing;
    final built = (buildOverride ?? build)(key);
    _store[key] = built;
    return built;
  }

  /// Drops the cached value for [key], if present. Safe to call repeatedly.
  bool remove(K key) => _store.remove(key) != null;

  /// Removes every entry. Used on sign-out / session reset.
  void clear() => _store.clear();

  int get length => _store.length;

  bool containsKey(K key) => _store.containsKey(key);
}
