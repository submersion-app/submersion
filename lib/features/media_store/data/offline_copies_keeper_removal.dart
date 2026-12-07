part of 'offline_copies_keeper.dart';

// Removing kept copies (issue #5443): a removal is final, so it never runs
// beside a pass that could keep something after it.
extension _Removal on OfflineCopiesKeeper {
  /// Runs [remove] alone: stops the download under way, waits for the pass
  /// to end (it stops at its next item or chunk), and holds new passes until
  /// [remove] is done. A pass asked for meanwhile runs after it.
  Future<void> _exclusively(Future<void> Function() remove) async {
    _removals++;
    // A pass under way stops early, perhaps between items with nothing cut
    // short: it runs again once the removal is done.
    if (_running != null) _afterRemoval = true;
    try {
      cancelCurrent();
      for (var running = _running; running != null; running = _running) {
        await running;
      }
      await remove();
    } finally {
      _removals--;
    }
    if (_removals == 0 && _afterRemoval && !_disposed) {
      _afterRemoval = false;
      unawaited(reconcile());
    }
  }

  Future<void> _removeType(MediaType type) async {
    final types = await _candidates.typesOfHashes();
    bool goes(String hash) => (types[hash] ?? type) == type;
    for (final hash in await _everyKeptHash()) {
      if (goes(hash)) await _kept.remove(hash);
    }
    for (final name in await _kept.partialHashes()) {
      if (goes(_hashOfPartial(name))) await _kept.discardPartial(name);
    }
    // The last switch turned off ends passes at the all-off guard, before
    // the tail that drops failures no longer wanted, so drop them here.
    await _failures.keepOnly({
      for (final MapEntry(key: hash, value: t) in types.entries)
        if (t != type) hash,
    });
  }

  Future<void> _removeAll() async {
    await _kept.clearAll();
    await _failures.keepOnly(const {});
  }

  /// Hashes with a kept copy or a kept thumbnail: a thumbnail can outlive
  /// its copy (a file that went missing, a removal that raced a pass).
  Future<Set<String>> _everyKeptHash() async => {
    ...await _kept.keptHashes(),
    ...await _kept.keptThumbHashes(),
  };
}
