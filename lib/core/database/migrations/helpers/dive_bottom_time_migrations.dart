part of '../app_database_migrations.dart';

/// The v132 and v146 bottom time recomputes from a dive's profile, split out
/// of dive_migrations.dart to keep it under the migration file size limit
/// (issue #6133).
extension DiveBottomTimeMigrations on AppDatabase {
  /// v132 data fix: older imports (Subsurface/MacDive/CSV routed through the
  /// UDDF entity importer) seeded `bottom_time` from the total-time `duration`,
  /// so bottom time was stored equal to `runtime`. For any such dive that also
  /// carries a profile, recompute bottom time from the PRIMARY profile the way
  /// [Dive.calculateBottomTimeFromProfile] did at v132 (time at/above 85% of
  /// max depth, a heuristic retired since, see the v146 fix below) and correct
  /// it only when the derived value is shorter than runtime.
  ///
  /// Deterministic on every device, so `hlc` is left untouched and no sync
  /// traffic is needed to converge (LWW falls back to the existing hlc /
  /// updated_at, exactly like the v124 legacy-attribute copy). PRAGMA-guarded
  /// for minimal old-schema fixtures. onUpgrade only -- never beforeOpen -- so
  /// a dive a user deliberately left with bottom_time == runtime (and no
  /// profile to prove otherwise) is never re-touched.
  Future<void> _backfillBottomTimeFromProfile() async {
    // PRAGMA-guarded like every other migration helper: minimal old-schema
    // test fixtures (and any DB that reached this block through a guarded
    // path) may lack the tables or the specific columns this reads, in which
    // case there is simply nothing to backfill.
    final diveCols = await customSelect("PRAGMA table_info('dives')").get();
    final diveColNames = diveCols.map((c) => c.read<String>('name')).toSet();
    if (!diveColNames.contains('bottom_time') ||
        !diveColNames.contains('runtime')) {
      return;
    }
    final profileCols = await customSelect(
      "PRAGMA table_info('dive_profiles')",
    ).get();
    final profileColNames = profileCols
        .map((c) => c.read<String>('name'))
        .toSet();
    if (!profileColNames.contains('dive_id') ||
        !profileColNames.contains('is_primary') ||
        !profileColNames.contains('timestamp') ||
        !profileColNames.contains('depth')) {
      return;
    }

    final candidates = await customSelect(
      'SELECT id, runtime FROM dives '
      'WHERE bottom_time IS NOT NULL AND runtime IS NOT NULL '
      'AND bottom_time = runtime',
    ).get();

    var processed = 0;
    for (final candidate in candidates) {
      // On an imported library nearly every dive is a candidate, and during a
      // migration the executor is a synchronous main-isolate NativeDatabase:
      // drift's awaits complete in microtasks, so this loop would run as one
      // unbroken microtask chain that never reaches the timer/vsync queue —
      // freezing the migration spinner for the whole step. A real event-loop
      // yield every few dives lets the UI animate while the backfill runs.
      if (processed++ % 25 == 24) {
        await Future<void>.delayed(Duration.zero);
      }
      final diveId = candidate.read<String>('id');
      final runtimeSeconds = candidate.read<int>('runtime');

      // Primary profile rows only, mirroring the domain profile hydration in
      // DiveRepositoryImpl (is_primary = 1); mixing a secondary computer's rows
      // would compute the wrong bottom window.
      final points = await customSelect(
        'SELECT timestamp, depth FROM dive_profiles '
        'WHERE dive_id = ? AND is_primary = 1 '
        'ORDER BY timestamp ASC',
        variables: [Variable<String>(diveId)],
      ).get();

      final bottomSeconds = _bottomTimeSecondsFromProfileRows(points);
      if (bottomSeconds != null && bottomSeconds < runtimeSeconds) {
        await customStatement('UPDATE dives SET bottom_time = ? WHERE id = ?', [
          bottomSeconds,
          diveId,
        ]);
      }
    }
  }

  /// Bottom time in seconds from timestamp-ordered profile rows, replicating
  /// [Dive.calculateBottomTimeFromProfile] as it stood at v132: the span
  /// between the first and last samples at/above 85% of max depth. Returns
  /// null when the profile is too small or lacks a clear bottom window.
  int? _bottomTimeSecondsFromProfileRows(List<QueryRow> points) {
    if (points.length < 3) return null;

    var maxDepth = 0.0;
    for (final point in points) {
      final depth = point.read<double>('depth');
      if (depth > maxDepth) maxDepth = depth;
    }
    if (maxDepth <= 0) return null;

    final threshold = maxDepth * 0.85;

    int? descentEnd;
    for (final point in points) {
      if (point.read<double>('depth') >= threshold) {
        descentEnd = point.read<int>('timestamp');
        break;
      }
    }

    int? ascentStart;
    for (var i = points.length - 1; i >= 0; i--) {
      if (points[i].read<double>('depth') >= threshold) {
        ascentStart = points[i].read<int>('timestamp');
        break;
      }
    }

    if (descentEnd == null || ascentStart == null) return null;
    if (ascentStart <= descentEnd) return null;
    return ascentStart - descentEnd;
  }

  /// v146 data fix: the retired bottom-time heuristic (time at/above 85% of
  /// max depth -- kept frozen above in [_bottomTimeSecondsFromProfileRows])
  /// collapsed multilevel dives to their deepest segment: 10 min at 29 m
  /// followed by 40 min at 15 m reported ~9 min of bottom time. For any dive
  /// whose stored bottom_time exactly reproduces the old heuristic's output
  /// for its primary profile (in practice machine-derived by an import,
  /// download, or the v132 backfill; a user-typed value that coincidentally
  /// reproduces it is recomputed too, which still yields a
  /// profile-consistent result), recompute it with the multilevel-correct
  /// rule in [_multilevelBottomTimeSecondsFromProfileRows].
  ///
  /// Both algorithms are frozen private copies so every device computes
  /// identical values no matter which app version it migrates with; `hlc`
  /// is left untouched (deterministic local recompute, no sync traffic
  /// needed to converge, exactly like v132). onUpgrade only.
  Future<void> _recomputeMultilevelBottomTimes() async {
    final diveCols = await customSelect("PRAGMA table_info('dives')").get();
    final diveColNames = diveCols.map((c) => c.read<String>('name')).toSet();
    if (!diveColNames.contains('bottom_time')) {
      return;
    }
    final profileCols = await customSelect(
      "PRAGMA table_info('dive_profiles')",
    ).get();
    final profileColNames = profileCols
        .map((c) => c.read<String>('name'))
        .toSet();
    if (!profileColNames.contains('dive_id') ||
        !profileColNames.contains('is_primary') ||
        !profileColNames.contains('timestamp') ||
        !profileColNames.contains('depth')) {
      return;
    }

    final candidates = await customSelect(
      'SELECT id, bottom_time FROM dives WHERE bottom_time IS NOT NULL',
    ).get();

    var processed = 0;
    for (final candidate in candidates) {
      // Same event-loop yield as the v132 backfill: during a migration the
      // executor completes drift awaits in microtasks, so an unbroken loop
      // would freeze the migration progress spinner.
      if (processed++ % 25 == 24) {
        await Future<void>.delayed(Duration.zero);
      }
      final diveId = candidate.read<String>('id');
      final storedSeconds = candidate.read<int>('bottom_time');

      final points = await customSelect(
        'SELECT timestamp, depth FROM dive_profiles '
        'WHERE dive_id = ? AND is_primary = 1 '
        'ORDER BY timestamp ASC',
        variables: [Variable<String>(diveId)],
      ).get();

      // Fingerprint check: a value reproducing the old heuristic is
      // treated as machine-written and replaced (a coincidental user match
      // is recomputed too); anything else is user data and stays.
      final oldSeconds = _bottomTimeSecondsFromProfileRows(points);
      if (oldSeconds == null || oldSeconds != storedSeconds) continue;

      final newSeconds = _multilevelBottomTimeSecondsFromProfileRows(points);
      if (newSeconds != null && newSeconds != storedSeconds) {
        await customStatement('UPDATE dives SET bottom_time = ? WHERE id = ?', [
          newSeconds,
          diveId,
        ]);
      }
    }
  }

  /// Multilevel-correct bottom time in seconds from timestamp-ordered
  /// profile rows: surface departure (first sample) to the last sample
  /// at/deeper than min(max(6 m, 33% of max depth), 85% of max depth).
  /// Frozen copy of the v146-era BottomTimeCalculator so the migration is
  /// deterministic across app versions; do not sync with later changes to
  /// the domain calculator.
  int? _multilevelBottomTimeSecondsFromProfileRows(List<QueryRow> points) {
    if (points.length < 3) return null;

    var maxDepth = 0.0;
    for (final point in points) {
      final depth = point.read<double>('depth');
      if (depth > maxDepth) maxDepth = depth;
    }
    if (maxDepth <= 0) return null;

    var threshold = maxDepth * 0.33;
    if (threshold < 6.0) threshold = 6.0;
    final cap = maxDepth * 0.85;
    if (threshold > cap) threshold = cap;

    int? ascentStart;
    for (var i = points.length - 1; i >= 0; i--) {
      if (points[i].read<double>('depth') >= threshold) {
        ascentStart = points[i].read<int>('timestamp');
        break;
      }
    }
    if (ascentStart == null) return null;

    final firstTimestamp = points.first.read<int>('timestamp');
    final bottomSeconds = ascentStart - firstTimestamp;
    return bottomSeconds > 0 ? bottomSeconds : null;
  }
}
