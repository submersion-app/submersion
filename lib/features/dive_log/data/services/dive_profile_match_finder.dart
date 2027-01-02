import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/services/dive_profile_matcher.dart';
import 'package:submersion/features/dive_log/domain/services/recorder_identity.dart';

/// A logged dive found by its depth profile (issue #6392).
class DiveProfileMatch {
  const DiveProfileMatch({
    required this.diveId,
    required this.fit,
    required this.clockOffsetSeconds,
  });

  /// The logged dive that matches.
  final String diveId;
  final ProfileFit fit;

  /// How far the searched recording's clock is ahead of the matching dive's,
  /// negative when it is behind. Not the difference of the two start times:
  /// one computer may have started recording later.
  final int clockOffsetSeconds;
}

/// Finds the logged dive another computer recorded when the clocks do not
/// agree: the candidates start within [window], and the depth profile alone
/// decides between them.
///
/// Made for one run over many dives (a download, a scan batch): dives read
/// once are kept, up to [_maxCached], so it must not outlive the run.
class DiveProfileMatchFinder {
  DiveProfileMatchFinder({
    AppDatabase? database,
    ProfileSeriesRepository? profiles,
  }) : _database = database,
       _profiles = profiles ?? ProfileSeriesRepository(database: database);

  /// A missed daylight saving change plus the drift of a clock nobody set for
  /// months.
  static const Duration window = Duration(hours: 2);

  static const int _maxCached = 256;
  static const _matcher = DiveProfileMatcher();

  final AppDatabase? _database;
  final ProfileSeriesRepository _profiles;
  final Map<String, _LoggedRecording?> _cache = {};

  AppDatabase get _db => _database ?? DatabaseService.instance.database;

  /// The logged dive a download of [recorder] is, or null when none fits or
  /// more than one does. A logged dive that names no computer can be the one:
  /// the diver confirms each suggestion. [diverId] null or blank searches every diver's
  /// dives, as the download's own matching does.
  Future<DiveProfileMatch?> findForDownload({
    required DateTime start,
    required Iterable<DepthReading> readings,
    required RecorderIdentity recorder,
    String? diverId,
  }) async {
    final trace = DepthTrace.of(readings);
    if (trace == null) return null;
    final scoped = diverId != null && diverId.trim().isNotEmpty;
    return _best(
      _LoggedRecording(
        id: null,
        startMs: start.millisecondsSinceEpoch,
        diverId: diverId,
        trace: trace,
        recorders: [recorder],
      ),
      scopeSql: scoped ? 'AND d.diver_id = ?3' : '',
      scope: [if (scoped) Variable<String>(diverId)],
      accepted: const {RecorderRelation.different, RecorderRelation.unknown},
    );
  }

  /// Whether the download's [readings] show another dive than the logged
  /// [diveId]. False when either has too little profile to tell.
  Future<bool> contradicts(
    String diveId,
    Iterable<DepthReading> readings,
  ) async {
    final trace = DepthTrace.of(readings);
    if (trace == null) return false;
    final logged = await _load(diveId);
    if (logged == null) return false;
    return !(_matcher.fit(logged.trace, trace)?.isMatch ?? false);
  }

  /// The other logged dive that is [diveId] recorded by another computer.
  /// Both have to name theirs: a dive that names none may be a second import
  /// of the same recording.
  /// Only a pair that choose each other counts, so either dive gives the same
  /// answer and a dive two others fit is left to the diver.
  ///
  /// [readings] is the dive's primary profile when the caller has read it
  /// already. Without a candidate near it no profile is read at all.
  Future<DiveProfileMatch?> findForDive(
    String diveId, {
    Iterable<DepthReading>? readings,
  }) async {
    if (!await _hasCandidate(diveId)) return null;
    final dive = await _load(diveId, readings: readings);
    if (dive == null) return null;
    final match = await _bestLogged(dive);
    if (match == null) return null;
    final other = await _load(match.diveId);
    if (other == null) return null;
    final back = await _bestLogged(other);
    return back?.diveId == diveId ? match : null;
  }

  /// Whether the stored summaries leave any dive to compare [diveId] with.
  Future<bool> _hasCandidate(String diveId) async {
    final start = diveStartMillisSql('d');
    final row = await _db
        .customSelect(
          'SELECT $start AS start_ms, d.diver_id, $_maxDepthSql AS depth '
          'FROM dives d WHERE d.id = ?1',
          variables: [Variable<String>(diveId)],
        )
        .getSingleOrNull();
    final startMs = row?.read<int?>('start_ms');
    final depth = row?.read<double?>('depth');
    if (row == null || startMs == null || depth == null) return false;
    final near = await _candidates(
      startMs: startMs,
      maxDepth: depth,
      exceptId: diveId,
      scopeSql: _sameDiverSql,
      scope: [Variable<String>(row.read<String?>('diver_id'))],
    );
    return near.isNotEmpty;
  }

  /// `IS`: dives with no diver are one scope of their own, as in the quality
  /// scan's neighbour window.
  static const _sameDiverSql = 'AND d.diver_id IS ?3';

  static const _maxDepthSql =
      '(SELECT MAX(s.max_depth) FROM dive_profile_series s '
      'WHERE s.dive_id = d.id AND s.is_primary = 1)';

  /// The dives within [window] of [startMs] whose stored maximum depth fits.
  Future<List<String>> _candidates({
    required int startMs,
    required double maxDepth,
    required String? exceptId,
    required String scopeSql,
    required List<Variable> scope,
  }) async {
    final start = diveStartMillisSql('d');
    final rows = await _db
        .customSelect(
          'SELECT d.id AS id, $_maxDepthSql AS depth '
          'FROM dives d WHERE $start BETWEEN ?1 AND ?2 '
          'AND NOT ${diveUnfilledSql('d')} $scopeSql',
          variables: [
            Variable<int>(startMs - window.inMilliseconds),
            Variable<int>(startMs + window.inMilliseconds),
            ...scope,
          ],
        )
        .get();
    return [
      for (final row in rows)
        if (row.read<String>('id') case final id when id != exceptId)
          if (row.read<double?>('depth') case final depth?
              when DiveProfileMatcher.depthsCompatible(depth, maxDepth))
            id,
    ];
  }

  Future<DiveProfileMatch?> _bestLogged(_LoggedRecording dive) => _best(
    dive,
    scopeSql: _sameDiverSql,
    scope: [Variable<String>(dive.diverId)],
    accepted: const {RecorderRelation.different},
  );

  Future<DiveProfileMatch?> _best(
    _LoggedRecording recording, {
    required String scopeSql,
    required List<Variable> scope,
    required Set<RecorderRelation> accepted,
  }) async {
    final candidates = await _candidates(
      startMs: recording.startMs,
      maxDepth: recording.trace.maxDepth,
      exceptId: recording.id,
      scopeSql: scopeSql,
      scope: scope,
    );
    final fits = <_LoggedRecording, ProfileFit>{};
    for (final id in candidates) {
      final other = await _load(id);
      if (other == null) continue;
      final relation = relateRecorders(recording.recorders, other.recorders);
      if (!accepted.contains(relation)) continue;
      final fit = _matcher.fit(other.trace, recording.trace);
      if (fit == null) continue;
      // They agree sample for sample: one recording stored twice, whatever
      // the two copies call their computer.
      if (fit.depthError < DiveProfileMatcher.sameRecordingMeters) continue;
      fits[other] = fit;
    }
    final best = _matcher.pick(fits);
    if (best == null) return null;
    return DiveProfileMatch(
      diveId: best.key.id!,
      fit: best.value,
      clockOffsetSeconds:
          ((recording.startMs - best.key.startMs) / 1000).round() -
          best.value.offsetSeconds,
    );
  }

  Future<_LoggedRecording?> _load(
    String diveId, {
    Iterable<DepthReading>? readings,
  }) async {
    if (_cache.containsKey(diveId)) return _cache[diveId];
    final loaded = await _read(diveId, readings);
    if (_cache.length >= _maxCached) _cache.remove(_cache.keys.first);
    return _cache[diveId] = loaded;
  }

  Future<_LoggedRecording?> _read(
    String diveId,
    Iterable<DepthReading>? readings,
  ) async {
    final row = await _db
        .customSelect(
          'SELECT ${diveStartMillisSql('d')} AS start_ms, d.diver_id, '
          '${diveUnfilledSql('d')} AS unfilled FROM dives d WHERE d.id = ?1',
          variables: [Variable<String>(diveId)],
        )
        .getSingleOrNull();
    final startMs = row?.read<int?>('start_ms');
    if (row == null || startMs == null || row.read<bool>('unfilled')) {
      return null;
    }
    final trace = DepthTrace.of(
      readings ??
          [
            for (final s in await _profiles.getSeriesForDive(
              diveId,
              primaryOnly: true,
            ))
              for (final p in s.samples) (seconds: p.timestamp, depth: p.depth),
          ],
    );
    if (trace == null) return null;
    return _LoggedRecording(
      id: diveId,
      startMs: startMs,
      diverId: row.read<String?>('diver_id'),
      trace: trace,
      recorders: await _recorders(diveId),
    );
  }

  /// Every computer the dive names, on its own row and on each of its
  /// sources, a registered one completed with its model and serial.
  Future<List<RecorderIdentity>> _recorders(String diveId) async {
    String filled(String column, String registered) =>
        "COALESCE(NULLIF(TRIM(x.$column), ''), c.$registered) AS $column";
    final rows = await _db
        .customSelect(
          'SELECT x.computer_id, ${filled('model', 'model')}, '
          '${filled('serial', 'serial_number')} FROM ('
          'SELECT computer_id, dive_computer_model AS model, '
          'dive_computer_serial AS serial FROM dives WHERE id = ?1 '
          'UNION SELECT computer_id, computer_model, computer_serial '
          'FROM dive_data_sources WHERE dive_id = ?1) x '
          'LEFT JOIN dive_computers c ON c.id = x.computer_id',
          variables: [Variable<String>(diveId)],
        )
        .get();
    return [
      for (final r in rows)
        RecorderIdentity(
          computerId: r.read<String?>('computer_id'),
          model: r.read<String?>('model'),
          serial: r.read<String?>('serial'),
        ),
    ].where((r) => !r.isBlank).toList();
  }
}

class _LoggedRecording {
  const _LoggedRecording({
    required this.id,
    required this.startMs,
    required this.diverId,
    required this.trace,
    required this.recorders,
  });

  /// Null for a download, which is not in the log yet.
  final String? id;
  final int startMs;
  final String? diverId;
  final DepthTrace trace;
  final List<RecorderIdentity> recorders;
}
