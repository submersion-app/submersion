/// Remembers one slow answer per key for [ttl], and shares one still being
/// worked out.
///
/// The memo holds the in-flight future, so concurrent callers of one key make
/// one call. [ttl] is measured from when an answer COMPLETES, and one in
/// flight never expires: a mount that hangs for longer than [ttl] would
/// otherwise expire mid-call and let the next caller start a second hang. An
/// answer that threw is still an answer that cost a filesystem round trip, so
/// it is kept as long as any other.
class ExpiringMemo<K, V> {
  ExpiringMemo({required this.ttl, DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final Duration ttl;
  final DateTime Function() _now;
  final Map<K, _Entry<V>> _entries = {};

  /// [key]'s answer, from [make] when there is none young enough.
  Future<V> get(K key, Future<V> Function() make) {
    final now = _now();
    _entries.removeWhere((_, entry) => entry.isStale(now, ttl));
    final kept = _entries[key];
    if (kept != null) return kept.future;
    final entry = _Entry(make());
    _entries[key] = entry;
    entry.future.then(
      (_) => entry.completedAt = _now(),
      onError: (Object _) => entry.completedAt = _now(),
    );
    return entry.future;
  }
}

class _Entry<V> {
  _Entry(this.future);

  final Future<V> future;
  DateTime? completedAt;

  bool isStale(DateTime now, Duration ttl) {
    final at = completedAt;
    return at != null && now.difference(at) >= ttl;
  }
}
