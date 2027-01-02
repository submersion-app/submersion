import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_series_codec.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_series_codec_exception.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series_revision.dart';
import 'package:submersion/features/dive_log/domain/services/profile_depth_summary.dart';
import 'package:submersion/features/dive_log/domain/services/profile_sample_dedupe.dart';
import 'package:submersion/features/dive_log/domain/services/profile_series_merge.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_row_decoder.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/services/profile_live_edits.dart';

// The identity of one `dive_profile_series` row (read without its blob by
// [ProfileSeriesRepository.getIdentitiesForDive]) and the rule naming the
// live edits among them live in the domain, so code below the database
// layer can use them without importing this repository.
export 'package:submersion/features/dive_log/domain/services/profile_live_edits.dart'
    show ProfileSeriesIdentity;

/// Every read and write of `dive_profile_series`. The only production code
/// that encodes or decodes profile samples, apart from the migration packer.
///
/// Zero-arg like `TankPressureRepository`: the database is the
/// `DatabaseService` singleton, so `setUpTestDatabase()` composes with it.
class ProfileSeriesRepository {
  ProfileSeriesRepository({
    SyncRepository? syncRepository,
    AppDatabase? database,
  }) : _syncRepository = syncRepository ?? SyncRepository(database: database),
       _database = database;

  /// The sync entity type; also the `hlcTargets` key.
  static const String entityType = 'diveProfileSeries';

  static const ProfileSeriesCodec _codec = ProfileSeriesCodec();
  static const String _historyTable = 'dive_profile_series_history';

  final AppDatabase? _database;
  AppDatabase get _db => _database ?? DatabaseService.instance.database;
  final SyncRepository _syncRepository;
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(ProfileSeriesRepository);

  /// Inserts one series and marks it pending so it gets an HLC.
  ///
  /// [samples] must be non-empty; any order, the repository sorts by
  /// timestamp (stable) and drops exact duplicates. Throws [ArgumentError]
  /// on an empty list. Returns the row id.
  ///
  /// [activatedAt], when absent, is [now] for a primary series and null for
  /// a demoted one: a series inserted live is its source's newest chosen
  /// generation. A caller copying an existing series passes the original's
  /// value, null included, so the copies rank as the originals did even
  /// where the copy's primary flag differs (issue #3189).
  Future<String> insertSeries({
    required String diveId,
    String? computerId,
    String? sourceId,
    bool isPrimary = true,
    required List<ProfileSample> samples,
    String? parentSeriesId,
    String revisionKind = 'create',
    String? id,
    Value<int?> activatedAt = const Value.absent(),
    bool? isEdit,
    int? now,
  }) async {
    final encoded = _codec.encode(
      dedupeExactSamples(_sortedByTimestamp(samples)),
    );
    final summary = encoded.summary;
    final contentHash = _seriesContentHash(encoded.bytes);
    final rowId = id ?? _uuid.v4();
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    // One transaction, like every other mutator here: a row that commits
    // without its sync bookkeeping carries no HLC, and the strict watermark
    // comparison then hides it from every incremental export.
    await _db.transaction(() async {
      await _db
          .into(_db.diveProfileSeries)
          .insert(
            DiveProfileSeriesCompanion.insert(
              id: rowId,
              diveId: diveId,
              computerId: Value(computerId),
              sourceId: Value(sourceId),
              isPrimary: Value(isPrimary),
              sampleCount: summary.sampleCount,
              startTimestamp: summary.startTimestamp,
              endTimestamp: summary.endTimestamp,
              maxDepth: summary.maxDepth,
              firstDepth: summary.firstDepth,
              lastDepth: summary.lastDepth,
              hasDecoType: Value(summary.hasDecoType),
              hasDecoStop: Value(summary.hasDecoStop),
              hasPositiveCeiling: Value(summary.hasPositiveCeiling),
              codecVersion: encoded.codecVersion,
              samples: encoded.bytes,
              createdAt: nowMs,
              updatedAt: nowMs,
              activatedAt: activatedAt.present
                  ? activatedAt
                  : Value(isPrimary ? nowMs : null),
              isEdit: Value(isEdit),
            ),
          );
      await _upsertHistoryNode(
        seriesId: rowId,
        diveId: diveId,
        parentSeriesId: parentSeriesId,
        contentHash: contentHash,
        revisionKind: revisionKind,
        createdAt: nowMs,
      );
      await _markPending(rowId, nowMs);
    });
    SyncEventBus.notifyLocalChange();
    return rowId;
  }

  /// Slides every sample of [series] by [seconds] (negative moves them
  /// earlier), in place. For a dive whose timeline gets a new zero: the
  /// recording itself is unchanged, so unlike an edit this adds no revision,
  /// and each series keeps its id, its flags and its place in the lineage.
  Future<void> shiftSamples(
    Iterable<ProfileSeries> series,
    int seconds, {
    required int now,
  }) async {
    if (seconds == 0) return;
    await _db.transaction(() async {
      for (final s in series) {
        final encoded = _codec.encode([
          for (final p in s.samples) p.shiftedBy(seconds),
        ]);
        await (_db.update(
          _db.diveProfileSeries,
        )..where((t) => t.id.equals(s.id))).write(
          DiveProfileSeriesCompanion(
            startTimestamp: Value(encoded.summary.startTimestamp),
            endTimestamp: Value(encoded.summary.endTimestamp),
            codecVersion: Value(encoded.codecVersion),
            samples: Value(encoded.bytes),
            updatedAt: Value(now),
          ),
        );
        await _db.customStatement(
          'UPDATE $_historyTable SET content_hash = ? WHERE series_id = ?',
          [_seriesContentHash(encoded.bytes), s.id],
        );
        await _markPending(s.id, now);
      }
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Replaces the samples of the series [seriesId] with [samples], in place:
  /// it keeps its id, its flags and its place in the lineage, and no
  /// revision is added. For a profile that is regenerated rather than
  /// edited, such as a planned dive's entry rewritten from its plan.
  Future<void> replaceSamples(
    String seriesId,
    List<ProfileSample> samples, {
    required int now,
  }) async {
    final encoded = _codec.encode(
      dedupeExactSamples(_sortedByTimestamp(samples)),
    );
    final summary = encoded.summary;
    await _db.transaction(() async {
      await (_db.update(
        _db.diveProfileSeries,
      )..where((t) => t.id.equals(seriesId))).write(
        DiveProfileSeriesCompanion(
          sampleCount: Value(summary.sampleCount),
          startTimestamp: Value(summary.startTimestamp),
          endTimestamp: Value(summary.endTimestamp),
          maxDepth: Value(summary.maxDepth),
          firstDepth: Value(summary.firstDepth),
          lastDepth: Value(summary.lastDepth),
          hasDecoType: Value(summary.hasDecoType),
          hasDecoStop: Value(summary.hasDecoStop),
          hasPositiveCeiling: Value(summary.hasPositiveCeiling),
          codecVersion: Value(encoded.codecVersion),
          samples: Value(encoded.bytes),
          updatedAt: Value(now),
        ),
      );
      await _db.customStatement(
        'UPDATE $_historyTable SET content_hash = ? WHERE series_id = ?',
        [_seriesContentHash(encoded.bytes), seriesId],
      );
      await _markPending(seriesId, now);
    });
    SyncEventBus.notifyLocalChange();
  }

  /// The currently active primary series id for [diveId], or null when the
  /// dive has no primary series.
  Future<String?> primarySeriesIdForDive(String diveId) async {
    final rows = await _db
        .customSelect(
          'SELECT id FROM dive_profile_series '
          'WHERE dive_id = ? AND is_primary = 1 '
          'ORDER BY start_timestamp DESC, id DESC LIMIT 1',
          variables: [Variable<String>(diveId)],
        )
        .get();
    return rows.isEmpty ? null : rows.first.read<String>('id');
  }

  /// The parent revision id of [seriesId], or null when this series is a root
  /// revision.
  Future<String?> parentSeriesIdOf(String seriesId) async {
    final rows = await _db
        .customSelect(
          'SELECT parent_series_id FROM $_historyTable WHERE series_id = ? '
          'LIMIT 1',
          variables: [Variable<String>(seriesId)],
        )
        .get();
    return rows.isEmpty ? null : rows.first.read<String?>('parent_series_id');
  }

  /// Every revision node of [diveId], newest first.
  Future<List<ProfileSeriesRevision>> getRevisionsForDive(String diveId) async {
    final rows = await _db
        .customSelect(
          'SELECT '
          'h.series_id, h.dive_id, h.parent_series_id, h.root_series_id, '
          'h.content_hash, h.revision_kind, h.created_at, '
          'COALESCE(s.is_primary, 0) AS is_active, '
          's.source_id, s.computer_id '
          'FROM $_historyTable h '
          'LEFT JOIN dive_profile_series s ON s.id = h.series_id '
          'WHERE h.dive_id = ? '
          'ORDER BY h.created_at DESC, h.series_id DESC',
          variables: [Variable<String>(diveId)],
        )
        .get();
    return [
      for (final row in rows)
        ProfileSeriesRevision(
          seriesId: row.read<String>('series_id'),
          diveId: row.read<String>('dive_id'),
          parentSeriesId: row.read<String?>('parent_series_id'),
          rootSeriesId: row.read<String>('root_series_id'),
          contentHash: row.read<String>('content_hash'),
          revisionKind: row.read<String>('revision_kind'),
          createdAt: row.read<int>('created_at'),
          isActive: row.read<int>('is_active') == 1,
          sourceId: row.read<String?>('source_id'),
          computerId: row.read<String?>('computer_id'),
        ),
    ];
  }

  /// Every revision node of [diveIds], keyed by dive id, newest first per dive.
  ///
  /// Dives without history rows are absent from the map.
  Future<Map<String, List<ProfileSeriesRevision>>> getRevisionsForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};
    final byDive = <String, List<ProfileSeriesRevision>>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT '
            'h.series_id, h.dive_id, h.parent_series_id, h.root_series_id, '
            'h.content_hash, h.revision_kind, h.created_at, '
            'COALESCE(s.is_primary, 0) AS is_active '
            'FROM $_historyTable h '
            'LEFT JOIN dive_profile_series s ON s.id = h.series_id '
            'WHERE h.dive_id IN ($placeholders) '
            'ORDER BY h.dive_id ASC, h.created_at DESC, h.series_id DESC',
            variables: [for (final diveId in chunk) Variable<String>(diveId)],
          )
          .get();
      for (final row in rows) {
        final revision = ProfileSeriesRevision(
          seriesId: row.read<String>('series_id'),
          diveId: row.read<String>('dive_id'),
          parentSeriesId: row.read<String?>('parent_series_id'),
          rootSeriesId: row.read<String>('root_series_id'),
          contentHash: row.read<String>('content_hash'),
          revisionKind: row.read<String>('revision_kind'),
          createdAt: row.read<int>('created_at'),
          isActive: row.read<int>('is_active') == 1,
        );
        byDive.putIfAbsent(revision.diveId, () => []).add(revision);
      }
    }
    return byDive;
  }

  /// Makes one existing series, with its segment siblings, the active
  /// primary profile of [diveId].
  ///
  /// A live profile can span several series: one recording split over
  /// disjoint time ranges (a merged split dive) is promoted as a set by
  /// [promoteWinnerOwnedBy]. An edit replaces that whole set but its history
  /// row names a single parent, so activating the parent also brings back
  /// every series from the same recording (same source and computer) that
  /// overlaps neither the target nor another sibling already chosen.
  ///
  /// No profile blob is copied: this only flips `is_primary` flags and stamps
  /// changed rows pending for sync.
  Future<void> activateSeriesForDive({
    required String diveId,
    required String seriesId,
    int? now,
  }) async {
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    var changed = false;
    await _db.transaction(() async {
      // Read inside the transaction so a concurrent delete or sync cannot
      // leave the dive with no primary series.
      final target =
          await (_db.select(_db.diveProfileSeries)
                ..where((t) => t.id.equals(seriesId) & t.diveId.equals(diveId)))
              .getSingleOrNull();
      if (target == null) return;
      changed = true;

      final rows = await _rowsByStart(diveId);
      final live = _segmentsOf(target, rows);
      final liveIds = {for (final row in live) row.id};
      final toDemote = [
        for (final r in rows)
          if (r.isPrimary && !liveIds.contains(r.id)) r.id,
      ];
      final toPromote = [
        for (final r in live)
          if (!r.isPrimary) r.id,
      ];

      if (toDemote.isNotEmpty) {
        await (_db.update(
          _db.diveProfileSeries,
        )..where((t) => t.id.isIn(toDemote))).write(
          DiveProfileSeriesCompanion(
            isPrimary: const Value(false),
            updatedAt: Value(nowMs),
          ),
        );
        for (final id in toDemote) {
          await _markPending(id, nowMs);
        }
      }

      // A series made live by choice is its source's newest chosen
      // generation, so a later primary swap back to the source promotes it
      // over a newer edit it was chosen over (issue #3189).
      if (toPromote.isNotEmpty) {
        await (_db.update(
          _db.diveProfileSeries,
        )..where((t) => t.id.isIn(toPromote))).write(
          DiveProfileSeriesCompanion(
            isPrimary: const Value(true),
            updatedAt: Value(nowMs),
            activatedAt: Value(nowMs),
          ),
        );
        for (final id in toPromote) {
          await _markPending(id, nowMs);
        }
      }
    });
    if (changed) SyncEventBus.notifyLocalChange();
  }

  /// Deletes [seriesId] when it is a demoted manual edit (no computer), the
  /// state a profile undo leaves the edit it reverted. A computer series or
  /// a series that is live again is never touched. One tombstone; the
  /// history row goes with it by cascade.
  Future<List<String>> deleteUndoneEdit(String seriesId) => _delete(
    (t) =>
        t.id.equals(seriesId) &
        t.computerId.isNull() &
        t.isPrimary.equals(false),
  );

  /// Timestamp order, ties in input order. Every writer hands over whatever
  /// order it has; the codec and every reader assume ascending timestamps.
  static List<ProfileSample> _sortedByTimestamp(List<ProfileSample> samples) {
    final indexed = [
      for (var i = 0; i < samples.length; i++) (samples[i].timestamp, i),
    ];
    indexed.sort((a, b) {
      final byTime = a.$1.compareTo(b.$1);
      return byTime != 0 ? byTime : a.$2.compareTo(b.$2);
    });
    return [for (final e in indexed) samples[e.$2]];
  }

  /// Latest selection of a recording being replaced within a source.
  Future<int?> latestActivation(String diveId, Set<String> ids) async {
    if (ids.isEmpty) return null;
    final table = _db.diveProfileSeries;
    final rows =
        await (_db.selectOnly(table)
              ..addColumns([table.id, table.activatedAt])
              ..where(table.diveId.equals(diveId)))
            .get();
    return rows
        .where((r) => ids.contains(r.read(table.id)))
        .map((r) => r.read(table.activatedAt))
        .nonNulls
        .maxOrNull;
  }

  /// Compare decoded samples so an older codec or backfilled hash can still
  /// match an existing history revision.
  Future<bool> anySeriesMatches(
    Set<String> ids,
    List<ProfileSample> samples,
  ) async {
    if (ids.isEmpty) return false;
    final normalized = dedupeExactSamples(_sortedByTimestamp(samples));
    for (final id in ids) {
      final existing = await getSeriesById(id);
      if (existing != null &&
          const ListEquality<ProfileSample>().equals(
            existing.samples,
            normalized,
          )) {
        return true;
      }
    }
    return false;
  }

  /// Every series of [diveId], decoded, oldest start first and then by id
  /// so the order is stable. [primaryOnly] keeps only `is_primary` rows.
  Future<List<ProfileSeries>> getSeriesForDive(
    String diveId, {
    bool primaryOnly = false,
  }) async {
    final query = _db.select(_db.diveProfileSeries)
      ..where((t) => t.diveId.equals(diveId))
      ..orderBy([
        (t) => OrderingTerm.asc(t.startTimestamp),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (primaryOnly) {
      query.where((t) => t.isPrimary.equals(true));
    }
    final rows = await query.get();
    return [for (final row in rows) ?_decodeOrNull(row)];
  }

  /// Every series of every dive in [diveIds], grouped by dive, each list in
  /// the same order [getSeriesForDive] uses. Dives without series are absent
  /// from the map, which is how a caller tells "not yet migrated" apart
  /// from "no samples". [diveIds] is queried in chunks (see [_chunks]), then
  /// the concatenated rows are sorted before grouping so the result is the
  /// same as one unchunked query would have produced.
  Future<Map<String, List<ProfileSeries>>> getSeriesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};
    final rows = await _rowsForDives(diveIds);
    final byDive = <String, List<ProfileSeries>>{};
    for (final row in rows) {
      final series = _decodeOrNull(row);
      if (series == null) continue;
      byDive.putIfAbsent(row.diveId, () => []).add(series);
    }
    return byDive;
  }

  Future<ProfileSeries?> getSeriesById(String id) async {
    final row = await (_db.select(
      _db.diveProfileSeries,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _decodeOrNull(row);
  }

  /// Whether [diveId] has any primary series. A count, so no blob is read
  /// or decoded.
  Future<bool> hasPrimarySeries(String diveId) async {
    final count = _db.diveProfileSeries.id.count();
    final query = _db.selectOnly(_db.diveProfileSeries)
      ..addColumns([count])
      ..where(
        _db.diveProfileSeries.diveId.equals(diveId) &
            _db.diveProfileSeries.isPrimary.equals(true),
      );
    return ((await query.getSingle()).read(count) ?? 0) > 0;
  }

  /// Whether [diveId] has any series row, primary or not. The writers use it
  /// where the legacy code counted `dive_profiles` rows.
  Future<bool> hasAnySeries(String diveId) async {
    final count =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([_db.diveProfileSeries.id.count()])
              ..where(_db.diveProfileSeries.diveId.equals(diveId)))
            .map((row) => row.read(_db.diveProfileSeries.id.count()))
            .getSingle();
    return (count ?? 0) > 0;
  }

  /// Whether [computerId] already contributed a series to [diveId]; the
  /// re-download guard.
  Future<bool> hasSeriesForComputer(String diveId, String computerId) async {
    final count =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([_db.diveProfileSeries.id.count()])
              ..where(
                _db.diveProfileSeries.diveId.equals(diveId) &
                    _db.diveProfileSeries.computerId.equals(computerId),
              ))
            .map((row) => row.read(_db.diveProfileSeries.id.count()))
            .getSingle();
    return (count ?? 0) > 0;
  }

  /// Whether the source identified by [sourceId] / [computerId] owns at least
  /// one series of [diveId]: the FK first, then the legacy null-source
  /// computer rule (the same predicate every ownership write uses).
  Future<bool> ownsAny(
    String diveId, {
    required String? sourceId,
    required String? computerId,
  }) => ownsAnyOf(diveId, [(sourceId: sourceId, computerId: computerId)]);

  /// [ownsAny] for any of several [owners].
  Future<bool> ownsAnyOf(
    String diveId,
    List<({String? sourceId, String? computerId})> owners,
  ) async {
    if (owners.isEmpty) return false;
    final count =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([_db.diveProfileSeries.id.count()])
              ..where(
                _db.diveProfileSeries.diveId.equals(diveId) &
                    _ownedByAny(_db.diveProfileSeries, owners),
              ))
            .map((row) => row.read(_db.diveProfileSeries.id.count()))
            .getSingle();
    return (count ?? 0) > 0;
  }

  /// Clears `is_primary` on the primary series of [diveId]. Returns how many
  /// rows changed; each changed row is marked pending. Series that are
  /// already demoted are not touched, so an untouched row keeps its
  /// `updated_at` and stays out of the next changeset.
  Future<int> demoteAll(String diveId, {int? now}) => _setPrimary(
    (t) => t.diveId.equals(diveId) & t.isPrimary.equals(true),
    value: false,
    now: now,
  );

  /// Demotes the selected live rows, retaining their samples and lineage.
  Future<int> demoteSeries(Set<String> ids) async {
    if (ids.isEmpty) return 0;
    return _setPrimary(
      (table) => table.id.isIn(ids) & table.isPrimary.equals(true),
      value: false,
      now: null,
    );
  }

  /// Sets `is_primary` on the series [sourceId] or [computerId] own.
  ///
  /// Ownership is the FK first, then the pre-v154 computer convention for
  /// rows that carry no source: `source_id = ?` OR (`source_id IS NULL` AND
  /// `computer_id IS ?`). The IS-semantics on the computer id are load
  /// bearing: `=` never matches NULL, which is how issue #1149 began.
  ///
  /// Promotes EVERY series the source owns, which is what the split path
  /// wants. Use [promoteWinnerOwnedBy] for a primary swap, where a series
  /// another one supersedes must stay demoted.
  Future<int> promoteOwnedBy(
    String diveId, {
    required String? sourceId,
    required String? computerId,
    int? now,
  }) => _setPrimary(
    (t) =>
        t.diveId.equals(diveId) &
        _ownedBy(t, sourceId: sourceId, computerId: computerId),
    value: true,
    now: now,
  );

  /// Sets `is_primary` on the series [sourceId] or [computerId] own that
  /// nothing else the source owns supersedes. Returns the promoted ids,
  /// empty when the source owns nothing.
  ///
  /// Ranking: the most recently activated series first (`activated_at`, set
  /// when a series is inserted live or chosen from history), then the
  /// null-computer series (a manual edit is the live version of its source's
  /// samples, the rule `restoreOriginalProfile` encodes), then the greatest
  /// id. Every key is a synced value, so every device resolves the same
  /// winners. `liveSeriesOf` applies the same ranking on read.
  ///
  /// The activation key comes first because the computer key cannot tell a
  /// file import's original from its edit (neither names a computer), nor
  /// one edit from the next, and the id is a random UUID (issue #3189).
  ///
  /// A lower-ranked series is superseded only where it overlaps a winner in
  /// time. `saveEditedProfile` does not replace what it supersedes: it
  /// demotes the original and inserts a second, null-computer generation
  /// over the same timestamps, so promoting the whole owned set would
  /// resurrect the original alongside the edit. That is what the retired
  /// row-per-sample SQL expressed as `ROW_NUMBER() OVER (PARTITION BY
  /// p.timestamp ...) WHERE rn = 1`: the winner at each timestamp. A series
  /// covering a range no winner touches loses no timestamp to a rival, so it
  /// is promoted too. Promoting only one series would have handed half its
  /// profile back to any dive whose source owns two segments over disjoint
  /// ranges, which is what a merge of one computer's split dive writes.
  ///
  /// The overlap test uses the stored `start_timestamp` / `end_timestamp`
  /// summary columns, so no blob is decoded: a superseding generation shares
  /// its original's range, and two segments of one dive do not. What counts
  /// as overlapping is [seriesCollide].
  Future<List<String>> promoteWinnerOwnedBy(
    String diveId, {
    required String? sourceId,
    required String? computerId,
    int? now,
  }) => promoteWinnersOwnedByAny(diveId, [
    (sourceId: sourceId, computerId: computerId),
  ], now: now);

  /// [promoteWinnerOwnedBy] for the several source rows of one recording: a
  /// Combine keeps a row and a series per segment, so the whole recording is
  /// live only when each segment's series is (issue #6318).
  ///
  /// What the first of [owners] owns ranks above the rest, so where two rows
  /// recorded the same time (one download stored twice) only the first's
  /// goes live.
  Future<List<String>> promoteWinnersOwnedByAny(
    String diveId,
    List<({String? sourceId, String? computerId})> owners, {
    int? now,
  }) async {
    if (owners.isEmpty) return const [];
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    final owned =
        await (_db.select(_db.diveProfileSeries)
              ..where((t) => t.diveId.equals(diveId) & _ownedByAny(t, owners))
              ..orderBy([
                (t) => OrderingTerm.desc(_ownedByAny(t, owners.take(1))),
                (t) => OrderingTerm(
                  expression: t.activatedAt,
                  mode: OrderingMode.desc,
                  nulls: NullsOrder.last,
                ),
                (t) => OrderingTerm.desc(t.computerId.isNull()),
                (t) => OrderingTerm.desc(t.id),
              ]))
            .get();
    if (owned.isEmpty) return const [];
    final winners = <DiveProfileSeriesRow>[];
    for (final candidate in owned) {
      final superseded = winners.any(
        (winner) => seriesCollide(_recordedBy(candidate), _recordedBy(winner)),
      );
      if (!superseded) winners.add(candidate);
    }
    final ids = [for (final winner in winners) winner.id];
    await _db.transaction(() async {
      await (_db.update(
        _db.diveProfileSeries,
      )..where((t) => t.id.isIn(ids))).write(
        DiveProfileSeriesCompanion(
          isPrimary: const Value(true),
          updatedAt: Value(nowMs),
        ),
      );
      for (final id in ids) {
        await _markPending(id, nowMs);
      }
    });
    SyncEventBus.notifyLocalChange();
    return ids;
  }

  /// Sets `is_primary` on every series [computerId] contributed, whatever
  /// source they carry. The multi-computer branch of a profile restore, where
  /// each computer's own samples become live again.
  /// The identity columns of [diveId]'s series, in series order, without
  /// touching the blobs.
  ///
  /// `computerId` and `isPrimary` live unencoded on the row, so a caller
  /// that only wants those must not go through [getSeriesForDive]: that
  /// inflates and column-decodes every sample of the dive to read them, on
  /// the UI isolate, per tick. It is also lossier for this purpose, because
  /// a blob that will not decode drops its whole row and with it a computer
  /// the dive really does have.
  Future<List<ProfileSeriesIdentity>> getIdentitiesForDive(
    String diveId,
  ) async {
    final rows =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([
                _db.diveProfileSeries.id,
                _db.diveProfileSeries.computerId,
                _db.diveProfileSeries.sourceId,
                _db.diveProfileSeries.isPrimary,
                _db.diveProfileSeries.isEdit,
              ])
              ..where(_db.diveProfileSeries.diveId.equals(diveId))
              ..orderBy([
                OrderingTerm.asc(_db.diveProfileSeries.startTimestamp),
                OrderingTerm.asc(_db.diveProfileSeries.id),
              ]))
            .get();
    return [for (final r in rows) _identityOf(r)];
  }

  /// The identity of a row selected with the identity columns.
  ProfileSeriesIdentity _identityOf(TypedResult r) => (
    id: r.read(_db.diveProfileSeries.id)!,
    computerId: r.read(_db.diveProfileSeries.computerId),
    sourceId: r.read(_db.diveProfileSeries.sourceId),
    isPrimary: r.read(_db.diveProfileSeries.isPrimary) ?? false,
    isEdit: r.read(_db.diveProfileSeries.isEdit),
  );

  /// Whether any series of [diveId] is attributed to [computerId], the
  /// exact predicate [promoteByComputer] promotes on.
  ///
  /// The demote-then-promote pair has to ask this first: promoting nothing
  /// after demoting everything leaves the dive with no primary series at
  /// all. [ownsAny] answers the source-grained question its own caller
  /// needs; this is the computer-grained twin.
  Future<bool> ownsComputer(String diveId, String computerId) async {
    final count =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([_db.diveProfileSeries.id.count()])
              ..where(
                _db.diveProfileSeries.diveId.equals(diveId) &
                    _db.diveProfileSeries.computerId.equals(computerId),
              ))
            .getSingle();
    return (count.read(_db.diveProfileSeries.id.count()) ?? 0) > 0;
  }

  ///
  /// Stamps `activated_at` like [activateSeriesForDive]: the restore chose
  /// these series, so a later swap must not rank an older edit above them.
  Future<int> promoteByComputer(String diveId, String computerId, {int? now}) =>
      _setPrimary(
        (t) => t.diveId.equals(diveId) & t.computerId.equals(computerId),
        value: true,
        activate: true,
        now: now,
      );

  /// Sets `is_primary` on every series of [diveId]. The single-computer
  /// branch of a profile restore, where nothing else can be the live series.
  /// Stamps `activated_at`, as [promoteByComputer] does.
  Future<int> promoteAll(String diveId, {int? now}) => _setPrimary(
    (t) => t.diveId.equals(diveId),
    value: true,
    activate: true,
    now: now,
  );

  /// The live series of [diveId] that are manual edits. An edit is live with
  /// no computer, the shape a file import's own series has, and one a
  /// computer delete leaves on a download's (issue #4529), so neither the
  /// computer nor the source alone can tell it apart.
  ///
  /// A series written since schema v357 says what it is in `is_edit`, which
  /// syncs (issue #4386); that answer is final either way. Only a series
  /// written before it, with the mark null, is read by its shape below.
  ///
  /// What gives an edit away is the generation it superseded, demoted beneath
  /// it: a series of the edit's own source, or one with no source at all. A
  /// demoted series another source owns says nothing, which is every dive
  /// with a second computer below an unedited file. History would name an
  /// edit outright, but it does not sync, so a peer holds the edit without it.
  ///
  /// A live series with no source counts whatever lies beneath it:
  /// `clearSource` strips the source of an edit that outlives its row, and a
  /// resync deletes what this does not name. The
  /// price is that a merge's surface fill can read as an edit here, which
  /// only makes a dive's depths come from the samples it shows.
  Future<Set<String>> liveEditIds(String diveId) async =>
      liveEditIdsOf(await getIdentitiesForDive(diveId));

  /// The sources owning a live series of each of [diveIds], read in chunks
  /// without the blobs. A dive whose live series name no source is absent.
  Future<Map<String, Set<String>>> liveSourceIdsForDives(
    Iterable<String> diveIds,
  ) async {
    final out = <String, Set<String>>{};
    for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
      for (final MapEntry(key: diveId, value: series)
          in (await _identitiesByDive(chunk)).entries) {
        final ids = {
          for (final s in series)
            if (s.isPrimary) ?s.sourceId,
        };
        if (ids.isNotEmpty) out[diveId] = ids;
      }
    }
    return out;
  }

  /// [liveEditIds] for each of [diveIds] that has a live edit, read in
  /// chunks without the blobs: a backup asks it of every dive it writes.
  Future<Map<String, Set<String>>> liveEditIdsForDives(
    List<String> diveIds,
  ) async {
    final out = <String, Set<String>>{};
    for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
      for (final MapEntry(key: diveId, value: series)
          in (await _identitiesByDive(chunk)).entries) {
        final editIds = liveEditIdsOf(series);
        if (editIds.isNotEmpty) out[diveId] = editIds;
      }
    }
    return out;
  }

  /// [liveEditIds] over [series] already read by [getIdentitiesForDive], for
  /// a caller that needs the identities as well (a re-parse, issue #4367).
  static Set<String> liveEditIdsOf(List<ProfileSeriesIdentity> series) =>
      profileLiveEditIds(series);

  /// The unmarked live series of [series] that have no computer and stand
  /// beside another live series of their source that has none either and is
  /// not a marked edit.
  ///
  /// A dive re-parsed before #3189 holds its recording live beside the edit
  /// that corrects it, and a computer delete strips the recording's computer.
  /// With both unmarked the two are alike in every column, and one of them
  /// is the edit, so a relink stamps neither and a re-parse replaces neither
  /// (issue #4529). Where the recording is marked as a parse, only the
  /// unmarked one is in doubt: it is named here, and the recording goes back
  /// to its computer. Beside a marked edit the unmarked one is the recording,
  /// and is not named.
  ///
  /// Not part of [liveEditIdsOf]: a reader that wants the dive's one edit
  /// cannot take two.
  static Set<String> liveTwinIdsOf(List<ProfileSeriesIdentity> series) {
    bool orphaned(ProfileSeriesIdentity s) =>
        s.isPrimary && s.computerId == null && s.sourceId != null;
    return {
      for (final s in series)
        if (orphaned(s) &&
            s.isEdit == null &&
            series.any(
              (o) =>
                  o.id != s.id &&
                  orphaned(o) &&
                  o.isEdit != true &&
                  o.sourceId == s.sourceId,
            ))
          s.id,
    };
  }

  /// The depth summary of the profile [diveId] shows, null with no readable
  /// live samples.
  Future<ProfileDepthSummary?> liveDepthSummary(String diveId) async =>
      profileDepthSummary(
        mergeSeriesPoints(await getSeriesForDive(diveId, primaryOnly: true)),
      );

  /// The depth summary of [diveId]'s live edit, null when [liveEditIds] finds
  /// none, so the dive's summary is its primary source's to set.
  Future<ProfileDepthSummary?> liveEditDepthSummary(String diveId) async =>
      (await liveEditIds(diveId)).isEmpty
      ? null
      : await liveDepthSummary(diveId);

  /// Stamps [sourceId] on every series of [diveId] that has no source yet
  /// (the first `dive_data_sources` row of a dive adopts the unattributed
  /// profile, issue #1149). Returns the number of series stamped.
  Future<int> adoptUnattributed(
    String diveId,
    String sourceId, {
    int? now,
  }) async {
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    final ids = await _ids(
      (t) => t.diveId.equals(diveId) & t.sourceId.isNull(),
    );
    if (ids.isEmpty) return 0;
    await _db.transaction(() async {
      await (_db.update(
        _db.diveProfileSeries,
      )..where((t) => t.id.isIn(ids))).write(
        DiveProfileSeriesCompanion(
          sourceId: Value(sourceId),
          updatedAt: Value(nowMs),
        ),
      );
      for (final id in ids) {
        await _markPending(id, nowMs);
      }
    });
    // Like every other mutator here: the rows just changed attribution, and
    // the sync surfaces watch this rather than the table tick.
    SyncEventBus.notifyLocalChange();
    return ids.length;
  }

  /// Re-inserts [row] verbatim, `created_at`, `updated_at` and `hlc`
  /// included: consolidation undo puts back the row it captured rather than
  /// re-encoding it, and a re-encode could differ byte for byte. When
  /// [markPending] the row is queued for sync, which restamps its hlc so the
  /// restore wins last-writer-wins on every peer.
  Future<void> restoreSeriesRow(
    DiveProfileSeriesRow row, {
    bool markPending = true,
    int? now,
  }) async {
    await _db.transaction(() async {
      await _db
          .into(_db.diveProfileSeries)
          .insertOnConflictUpdate(row.toCompanion(false));
      // The delete that preceded a restore logged a tombstone; left in place
      // it would ride the next changeset beside the upsert and delete the
      // restored row on every peer.
      await _syncRepository.removeDeletion(
        entityType: entityType,
        recordId: row.id,
      );
      if (markPending) {
        await _markPending(
          row.id,
          now ?? DateTime.now().millisecondsSinceEpoch,
        );
      }
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Deletes the revision nodes of [diveIds] ahead of their dives. Left to
  /// the cascade, which table goes first depends on the order the schema was
  /// built in, and a series going first clears its child's parent link
  /// through ON DELETE SET NULL before the change log copies that child.
  Future<void> deleteRevisionsForDives(List<String> diveIds) async {
    for (final chunk in seriesIdChunks(diveIds)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      await _db.customStatement(
        'DELETE FROM $_historyTable WHERE dive_id IN ($placeholders)',
        chunk,
      );
    }
  }

  /// Puts back revision nodes read by [getRevisionsForDives], once their
  /// series have returned through [restoreSeriesRow], which does not carry
  /// them: lineage is local to this device.
  /// A series that did not return is skipped, and a child whose parent did
  /// not return keeps no parent, as that parent's own delete leaves it.
  Future<void> restoreRevisions(
    Iterable<ProfileSeriesRevision> revisions,
  ) async {
    await _db.transaction(() async {
      for (final r in revisions) {
        await _db.customStatement(
          'INSERT OR REPLACE INTO $_historyTable '
          '(series_id, dive_id, parent_series_id, root_series_id, '
          'content_hash, revision_kind, created_at) '
          'SELECT ?, ?, (SELECT id FROM dive_profile_series WHERE id = ?), '
          '?, ?, ?, ? '
          'WHERE EXISTS (SELECT 1 FROM dive_profile_series WHERE id = ?)',
          [
            r.seriesId,
            r.diveId,
            r.parentSeriesId,
            r.rootSeriesId,
            r.contentHash,
            r.revisionKind,
            r.createdAt,
            r.seriesId,
          ],
        );
      }
    });
  }

  /// Writes `is_primary` = [value] on every matching series, marking each
  /// changed row pending. The write and the pending stamps are one
  /// transaction: a failure between them would leave rows whose flag moved
  /// but which no changeset will ever carry.
  Future<int> _setPrimary(
    Expression<bool> Function($DiveProfileSeriesTable t) where, {
    required bool value,
    required int? now,
    bool activate = false,
  }) async {
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    final ids = await _ids(where);
    if (ids.isEmpty) return 0;
    await _writeChunked(
      ids,
      DiveProfileSeriesCompanion(
        isPrimary: Value(value),
        updatedAt: Value(nowMs),
        activatedAt: activate ? Value(nowMs) : const Value.absent(),
      ),
      nowMs,
    );
    SyncEventBus.notifyLocalChange();
    return ids.length;
  }

  /// Deletes the series [sourceId] or [computerId] own (see
  /// [promoteOwnedBy] for the predicate), one tombstone per series.
  /// Returns the deleted ids.
  Future<List<String>> deleteOwnedBy(
    String diveId, {
    required String? sourceId,
    required String? computerId,
  }) => _delete(
    (t) =>
        t.diveId.equals(diveId) &
        _ownedBy(t, sourceId: sourceId, computerId: computerId),
  );

  /// Deletes every series of [diveId], one tombstone per series.
  Future<List<String>> deleteForDive(String diveId) =>
      _delete((t) => t.diveId.equals(diveId));

  /// Deletes the manual-edit series of [diveId]: primary and with no
  /// computer, which is exactly the set `restoreOriginalProfile` removes
  /// before putting a computer's own samples back. Returns the deleted ids,
  /// one tombstone each.
  Future<List<String>> deleteEditedSeries(String diveId) => _delete(
    (t) =>
        t.diveId.equals(diveId) &
        t.isPrimary.equals(true) &
        t.computerId.isNull(),
  );

  /// Deletes the series [computerId] contributed to [diveId], one tombstone
  /// per series. Returns the deleted ids.
  ///
  /// No null computer: the null strand holds every file import's series and
  /// the diver's edits, whatever source wrote them, and deleting it whole is
  /// how a re-parse took another source's profile (issue #4367). Scope a
  /// delete there by source, as [deleteOwnedBy] and [deleteByIds] do.
  Future<List<String>> deleteByComputer(String diveId, String computerId) =>
      _delete((t) => t.diveId.equals(diveId) & t.computerId.equals(computerId));

  /// Deletes exactly [ids], one tombstone each. Empty input is a no-op.
  Future<List<String>> deleteByIds(List<String> ids) =>
      ids.isEmpty ? Future.value(const []) : _delete((t) => t.id.isIn(ids));

  /// The series that make up one revision with [seriesId] of [diveId], the
  /// set [activateSeriesForDive] makes live together: the series itself and
  /// every disjoint segment of the same reading (same source and computer,
  /// not overlapping a segment already taken). Empty when [seriesId] is not
  /// a series of [diveId].
  Future<List<DiveProfileSeriesRow>> segmentsOfRevision(
    String diveId,
    String seriesId,
  ) async {
    final rows = await _rowsByStart(diveId);
    final target = rows.where((r) => r.id == seriesId).firstOrNull;
    return target == null ? const [] : _segmentsOf(target, rows);
  }

  Future<List<DiveProfileSeriesRow>> _rowsByStart(String diveId) =>
      (_db.select(_db.diveProfileSeries)
            ..where((t) => t.diveId.equals(diveId))
            ..orderBy([(t) => OrderingTerm.asc(t.startTimestamp)]))
          .get();

  /// [target] and the segments of its reading in [rows] (oldest start
  /// first) that go live with it.
  static List<DiveProfileSeriesRow> _segmentsOf(
    DiveProfileSeriesRow target,
    List<DiveProfileSeriesRow> rows,
  ) {
    final segments = <DiveProfileSeriesRow>[target];
    for (final row in rows) {
      if (row.id == target.id ||
          row.sourceId != target.sourceId ||
          row.computerId != target.computerId) {
        continue;
      }
      final overlaps = segments.any(
        (chosen) =>
            row.startTimestamp <= chosen.endTimestamp &&
            chosen.startTimestamp <= row.endTimestamp,
      );
      if (!overlaps) segments.add(row);
    }
    return segments;
  }

  /// Deletes the series row [seriesId] with its sync tombstone, and its local
  /// node in `dive_profile_series_history`, as one write.
  ///
  /// It deletes nothing else: profile events and gas switches belong to the
  /// dive, not to a series. A missing [seriesId] deletes nothing and logs no
  /// tombstone. It checks nothing else: a caller that needs the series to
  /// exist, or another revision to remain, checks that inside its own
  /// transaction (see `DiveRepository.deleteProfileSeriesWithHistoryForDive`).
  Future<void> deleteSeriesWithHistory(String seriesId) async {
    await _db.transaction(() async {
      final deleted = await (_db.delete(
        _db.diveProfileSeries,
      )..where((t) => t.id.equals(seriesId))).go();
      // A tombstone for a row that was never here would still delete it on
      // every peer.
      if (deleted > 0) {
        await _syncRepository.logDeletion(
          entityType: entityType,
          recordId: seriesId,
        );
      }

      await _db.customStatement(
        'DELETE FROM $_historyTable WHERE series_id = ?',
        [seriesId],
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Nulls `source_id` on every series of [sourceId] and restamps each, the
  /// `clearComputer` rule applied to the other identity column.
  ///
  /// `source_id` is ON DELETE SET NULL, so deleting the `dive_data_sources`
  /// row without this changes the series with no `updated_at` bump, no hlc
  /// restamp and nothing pending. This device then resolves ownership
  /// (`_ownedBy`, `getProfilesByDataSource`, `promoteWinnerOwnedBy`) as if
  /// the series were unattributed while every peer still resolves it to the
  /// deleted source, so the two group their source chips differently and a
  /// later `setPrimaryDataSource` picks a different primary on each. Nothing
  /// heals it either: a series row publishes only when its own hlc advances.
  ///
  /// Returns the number of series touched.
  Future<int> clearSource(String sourceId, {int? now}) async {
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    final ids = await _ids((t) => t.sourceId.equals(sourceId));
    if (ids.isEmpty) return 0;
    await _writeChunked(
      ids,
      DiveProfileSeriesCompanion(
        sourceId: const Value(null),
        updatedAt: Value(nowMs),
      ),
      nowMs,
    );
    SyncEventBus.notifyLocalChange();
    return ids.length;
  }

  /// Nulls `computer_id` on every series of [computerId] and restamps each
  /// (the FK's ON DELETE SET NULL would change the rows without an hlc bump,
  /// so peers would never learn). Returns the number of series touched.
  Future<int> clearComputer(String computerId, {int? now}) =>
      _setComputer(null, (t) => t.computerId.equals(computerId), now: now);

  /// Moves every series of [fromComputerIds] onto [toComputerId] and restamps
  /// each, for a dive computer merge (#645). Returns the number touched.
  ///
  /// Does not notify the sync bus: the merge runs this inside its own
  /// transaction and notifies once after commit, so a notification here
  /// would fire while the rows are still uncommitted.
  Future<int> repointComputer(
    List<String> fromComputerIds,
    String toComputerId, {
    int? now,
  }) {
    if (fromComputerIds.isEmpty) return Future.value(0);
    return _setComputer(
      toComputerId,
      (t) => t.computerId.isIn(fromComputerIds),
      now: now,
      notify: false,
    );
  }

  /// Diver reassignment: a computer that now belongs to [diverId] must not
  /// stay attributed on dives the diver does not own.
  Future<int> clearComputersOfDiverForForeignDives(
    String diverId, {
    int? now,
  }) => _setComputer(
    null,
    (t) =>
        t.computerId.isInQuery(
          _db.selectOnly(_db.diveComputers)
            ..addColumns([_db.diveComputers.id])
            ..where(_db.diveComputers.diverId.equals(diverId)),
        ) &
        t.diveId.isNotInQuery(
          _db.selectOnly(_db.dives)
            ..addColumns([_db.dives.id])
            ..where(_db.dives.diverId.equals(diverId)),
        ),
    now: now,
  );

  /// A recreated computer takes back the null-computer series of [diveIds]
  /// that it recorded. A series that names one of [sourceIds], the sources
  /// being relinked, is theirs exactly, as a tank is, however many computers
  /// read the dive (issue #4529). One that names no source is taken only
  /// where the dive has one computer source (the legacy `dive_profiles`
  /// relink, series twin). One that names another source is that source's
  /// and never taken.
  ///
  /// A manual edit is left alone, by the one rule every reader shares: a
  /// series marked as an edit, live or demoted (issue #4386), and an
  /// unmarked live one [liveEditIdsOf] reads as an edit by the generation
  /// demoted beneath it, or that [liveTwinIdsOf] finds beside a live
  /// recording that lost its computer too. `saveEditedProfile` gives an edit
  /// a null computer on purpose, not because a computer delete stripped one.
  /// Stamping it would hand it to the next re-parse of the dive, which
  /// replaces what its source owns, and a series is deleted whole: the
  /// correction would be gone here and tombstoned on every peer. The same
  /// rule spares a file-imported profile that `setPrimaryDataSource` promoted
  /// over the computer's samples.
  ///
  /// The demoted generation is still relinked. It really is the computer's
  /// own output, restoring its attribution is the point of the relink, and a
  /// re-parse that replaces a superseded generation replaces exactly what
  /// that computer produced. A marked edit demoted beneath a re-activated
  /// original does not shield that original either, which is relinked like
  /// any other.
  ///
  /// [notify] false leaves the sync bus alone, for a caller that runs this
  /// inside its own transaction and notifies once after commit: a
  /// notification here would publish uncommitted rows.
  Future<int> relinkComputer(
    String computerId,
    List<String> diveIds, {
    required Set<String> sourceIds,
    int? now,
    bool notify = true,
  }) async {
    if (diveIds.isEmpty) return 0;
    final seriesByDive = await _identitiesByDive(diveIds);
    final soleComputerSourceDives = await _divesWithOneComputerSource(diveIds);
    List<String> takenOf(String diveId, List<ProfileSeriesIdentity> series) {
      final spared = {...liveEditIdsOf(series), ...liveTwinIdsOf(series)};
      return [
        for (final s in series)
          if (s.computerId == null &&
              s.isEdit != true &&
              !spared.contains(s.id) &&
              (s.sourceId == null
                  ? soleComputerSourceDives.contains(diveId)
                  : sourceIds.contains(s.sourceId)))
            s.id,
      ];
    }

    return _setComputerOf(
      [
        for (final MapEntry(key: diveId, value: series) in seriesByDive.entries)
          ...takenOf(diveId, series),
      ],
      computerId,
      now: now,
      notify: notify,
    );
  }

  /// The identity columns of every series of [diveIds], by dive, without
  /// the blobs. One statement: the caller chunks [diveIds].
  Future<Map<String, List<ProfileSeriesIdentity>>> _identitiesByDive(
    List<String> diveIds,
  ) async {
    final t = _db.diveProfileSeries;
    final rows =
        await (_db.selectOnly(t)
              ..addColumns([
                t.id,
                t.diveId,
                t.computerId,
                t.sourceId,
                t.isPrimary,
                t.isEdit,
              ])
              ..where(t.diveId.isIn(diveIds)))
            .get();
    return rows
        .groupListsBy((r) => r.read(t.diveId)!)
        .map(
          (diveId, group) =>
              MapEntry(diveId, [for (final r in group) _identityOf(r)]),
        );
  }

  /// The dives of [diveIds] that exactly one downloaded source reads, the
  /// only ones where a series with no source has one possible computer.
  Future<Set<String>> _divesWithOneComputerSource(List<String> diveIds) async {
    final sources = _db.diveDataSources;
    final rows =
        await (_db.selectOnly(sources)
              ..addColumns([sources.diveId])
              ..where(
                sources.sourceFormat.equals('dive_computer') &
                    sources.diveId.isIn(diveIds),
              )
              ..groupBy([sources.diveId], having: sources.id.count().equals(1)))
            .get();
    return {for (final r in rows) r.read(sources.diveId)!};
  }

  Future<int> _setComputer(
    String? computerId,
    Expression<bool> Function($DiveProfileSeriesTable t) where, {
    int? now,
    bool notify = true,
  }) async =>
      _setComputerOf(await _ids(where), computerId, now: now, notify: notify);

  Future<int> _setComputerOf(
    List<String> ids,
    String? computerId, {
    int? now,
    bool notify = true,
  }) async {
    if (ids.isEmpty) return 0;
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    await _writeChunked(
      ids,
      DiveProfileSeriesCompanion(
        computerId: Value(computerId),
        updatedAt: Value(nowMs),
      ),
      nowMs,
    );
    if (notify) SyncEventBus.notifyLocalChange();
    return ids.length;
  }

  /// Where each series of [diveId] sits on the timeline, without its blob.
  ///
  /// [getRowsForDives] selects whole rows, so it reads every packed sample
  /// blob off disk even when the caller only wants the summary scalars beside
  /// them. This projects to the four columns a span needs, for callers on a
  /// UI path: `diveSegmentCountProvider` asks on every dive-detail open
  /// whether the dive can be separated (issue #1504), and a dive's samples
  /// are the most expensive thing it owns.
  ///
  /// Ordered like [getIdentitiesForDive], earliest first then by id.
  Future<
    List<({String id, String? sourceId, int startTimestamp, int endTimestamp})>
  >
  getSpansForDive(String diveId) async {
    final rows =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([
                _db.diveProfileSeries.id,
                _db.diveProfileSeries.sourceId,
                _db.diveProfileSeries.startTimestamp,
                _db.diveProfileSeries.endTimestamp,
              ])
              ..where(_db.diveProfileSeries.diveId.equals(diveId))
              ..orderBy([
                OrderingTerm.asc(_db.diveProfileSeries.startTimestamp),
                OrderingTerm.asc(_db.diveProfileSeries.id),
              ]))
            .get();
    return [
      for (final r in rows)
        (
          id: r.read(_db.diveProfileSeries.id)!,
          sourceId: r.read(_db.diveProfileSeries.sourceId),
          startTimestamp: r.read(_db.diveProfileSeries.startTimestamp)!,
          endTimestamp: r.read(_db.diveProfileSeries.endTimestamp)!,
        ),
    ];
  }

  /// Raw rows of every series of [diveIds], undecoded, for snapshots that
  /// restore them verbatim through [restoreSeriesRow] and for reads that
  /// decode them on a background isolate. For one dive, the rows come back in
  /// the order [getSeriesForDive] uses.
  Future<List<DiveProfileSeriesRow>> getRowsForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const [];
    return _rowsForDives(diveIds);
  }

  /// Every series of [diveIds] as [undecodedProfileSeriesRow] gives it, in
  /// [getRowsForDives]' order, with each blob left in the table.
  ///
  /// [getRowsForDives] plus [undecodedProfileSeriesRow] is the same answer
  /// but still copies every blob out of SQLite, which is what a read over a
  /// whole selection exists to avoid (issue #3856). A repeated id is read
  /// once, as one `IN (...)` read it.
  Future<List<ProfileSeries>> getUndecodedSeriesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const [];
    final table = _db.diveProfileSeries;
    final columns = [
      for (final column in table.$columns)
        if (column != table.samples) column.$name,
    ].join(', ');
    final rows = <DiveProfileSeriesRow>[];
    for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final selected = await _db
          .customSelect(
            'SELECT $columns FROM ${table.actualTableName} '
            'WHERE dive_id IN ($placeholders)',
            variables: [for (final diveId in chunk) Variable<String>(diveId)],
            readsFrom: {table},
          )
          .get();
      rows.addAll(
        selected.map(
          (row) => table.map({...row.data, table.samples.$name: Uint8List(0)}),
        ),
      );
    }
    rows.sort(_byDiveStartId);
    return rows.map(undecodedProfileSeriesRow).toList();
  }

  /// The ids of [diveIds]'s series whose packed blob does not decode.
  ///
  /// Reads swallow an unreadable blob so one bad row cannot blank a whole
  /// page, which is right for reading and wrong for a destructive
  /// operation: merge and consolidate re-base their sources and then delete
  /// them, so a blob that silently read as absent would be deleted with the
  /// dive that held it. They ask this first.
  Future<List<String>> unreadableSeriesIds(List<String> diveIds) async {
    if (diveIds.isEmpty) return const [];
    return [
      for (final row in await _rowsForDives(diveIds))
        if (_decodeOrNull(row) == null) row.id,
    ];
  }

  /// The primary rows of [diveIds] only, in the same order.
  ///
  /// The library-wide statistics aggregates count one stream per dive, so
  /// they want exactly these. Filtering in SQL rather than in Dart matters
  /// because the discarded rows are packed blobs: a dive whose original was
  /// demoted by an edit, or one logged by two computers, carries as much
  /// again in rows the aggregate would drop after reading them.
  Future<List<DiveProfileSeriesRow>> getPrimaryRowsForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const [];
    final rows = <DiveProfileSeriesRow>[];
    for (final chunk in seriesIdChunks(diveIds)) {
      rows.addAll(
        await (_db.select(
          _db.diveProfileSeries,
        )..where((t) => t.diveId.isIn(chunk) & t.isPrimary.equals(true))).get(),
      );
    }
    rows.sort(_byDiveStartId);
    return rows;
  }

  /// [diveIds] queried in chunks of at most [kSeriesIdChunkSize], concatenated and
  /// sorted by `(diveId, startTimestamp, id)`, which is the order a single
  /// unchunked query with that `ORDER BY` would have returned.
  ///
  /// Binding one SQL variable per dive id means an unchunked `IN (...)`
  /// clause over a whole library's filtered dive ids can exceed the
  /// engine's bound-variable ceiling. `DecoClassificationCacheRepository`
  /// measured that ceiling against the bundled engine at 32766 (SQLite's
  /// 3.32+ default): an unchunked query survives 2500 ids and only throws
  /// "too many SQL variables" past that. The chunk size stays at 900 for
  /// consistency with that repository and `SpeciesRepository` rather than
  /// for necessity.
  Future<List<DiveProfileSeriesRow>> _rowsForDives(List<String> diveIds) async {
    final rows = <DiveProfileSeriesRow>[];
    for (final chunk in seriesIdChunks(diveIds)) {
      rows.addAll(
        await (_db.select(
          _db.diveProfileSeries,
        )..where((t) => t.diveId.isIn(chunk))).get(),
      );
    }
    rows.sort(_byDiveStartId);
    return rows;
  }

  /// Applies [write] to [ids] in chunks of [kSeriesIdChunkSize] and marks each row
  /// pending, all in one transaction.
  ///
  /// Chunked for the reason the read helpers are: one bound variable per id,
  /// and these predicates are library-wide (clearComputer and
  /// clearComputersOfDiverForForeignDives match every series of a computer,
  /// not one dive's), so an unchunked `id.isIn(ids)` can pass the engine's
  /// bound-variable ceiling on exactly the databases that most need the
  /// operation to work.
  Future<void> _writeChunked(
    List<String> ids,
    DiveProfileSeriesCompanion write,
    int nowMs,
  ) async {
    await _db.transaction(() async {
      for (final chunk in seriesIdChunks(ids)) {
        await (_db.update(
          _db.diveProfileSeries,
        )..where((t) => t.id.isIn(chunk))).write(write);
        for (final id in chunk) {
          await _markPending(id, nowMs);
        }
      }
    });
  }

  static int _byDiveStartId(DiveProfileSeriesRow a, DiveProfileSeriesRow b) {
    final byDive = a.diveId.compareTo(b.diveId);
    if (byDive != 0) return byDive;
    final byStart = a.startTimestamp.compareTo(b.startTimestamp);
    if (byStart != 0) return byStart;
    return a.id.compareTo(b.id);
  }

  Expression<bool> _ownedBy(
    $DiveProfileSeriesTable t, {
    required String? sourceId,
    required String? computerId,
  }) {
    final bySource = sourceId == null
        ? const Constant<bool>(false)
        : t.sourceId.equals(sourceId);
    final byComputer =
        t.sourceId.isNull() &
        (computerId == null
            ? t.computerId.isNull()
            : t.computerId.equals(computerId));
    return bySource | byComputer;
  }

  static RecordedSpan _recordedBy(DiveProfileSeriesRow row) => (
    sourceId: row.sourceId,
    start: row.startTimestamp,
    end: row.endTimestamp,
  );

  Expression<bool> _ownedByAny(
    $DiveProfileSeriesTable t,
    Iterable<({String? sourceId, String? computerId})> owners,
  ) => Expression.or([
    for (final (:sourceId, :computerId) in owners)
      _ownedBy(t, sourceId: sourceId, computerId: computerId),
  ]);

  Future<List<String>> _ids(
    Expression<bool> Function($DiveProfileSeriesTable t) where,
  ) async {
    final query = _db.selectOnly(_db.diveProfileSeries)
      ..addColumns([_db.diveProfileSeries.id])
      ..where(where(_db.diveProfileSeries));
    final rows = await query.get();
    return [for (final row in rows) row.read(_db.diveProfileSeries.id)!];
  }

  Future<List<String>> _delete(
    Expression<bool> Function($DiveProfileSeriesTable t) where,
  ) async {
    final ids = await _ids(where);
    if (ids.isEmpty) return ids;
    // The tombstones and the delete are one logical write. A failure between
    // them would leave tombstones for rows that are still live here, and the
    // next sync would delete them on every peer.
    await _db.transaction(() async {
      for (final id in ids) {
        await _syncRepository.logDeletion(entityType: entityType, recordId: id);
      }
      // Chunked like the writers: one bound variable per id, and these
      // predicates reach beyond a single dive.
      for (final chunk in seriesIdChunks(ids)) {
        await (_db.delete(
          _db.diveProfileSeries,
        )..where((t) => t.id.isIn(chunk))).go();
      }
    });
    SyncEventBus.notifyLocalChange();
    return ids;
  }

  Future<void> _markPending(String id, int nowMs) =>
      _syncRepository.markRecordPending(
        entityType: entityType,
        recordId: id,
        localUpdatedAt: nowMs,
      );

  String _seriesContentHash(List<int> bytes) =>
      sha256.convert(bytes).toString();

  Future<void> _upsertHistoryNode({
    required String seriesId,
    required String diveId,
    required String? parentSeriesId,
    required String contentHash,
    required String revisionKind,
    required int createdAt,
  }) async {
    final rootSeriesId = parentSeriesId == null
        ? seriesId
        : await _rootSeriesIdOf(parentSeriesId) ?? parentSeriesId;

    await _db.customStatement(
      'INSERT OR IGNORE INTO $_historyTable '
      '(series_id, dive_id, parent_series_id, root_series_id, '
      'content_hash, revision_kind, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        seriesId,
        diveId,
        parentSeriesId,
        rootSeriesId,
        contentHash,
        revisionKind,
        createdAt,
      ],
    );
  }

  Future<String?> _rootSeriesIdOf(String seriesId) async {
    final rows = await _db
        .customSelect(
          'SELECT root_series_id FROM $_historyTable '
          'WHERE series_id = ? LIMIT 1',
          variables: [Variable<String>(seriesId)],
        )
        .get();
    return rows.isEmpty ? null : rows.first.read<String>('root_series_id');
  }

  /// Decodes one row, or returns null when its blob does not decode.
  ///
  /// One unreadable blob (a decode failure the writer never should have let
  /// through, but storage can still bit-rot) skips its own series rather
  /// than failing every read that touches the dive: the retired row-per-
  /// sample read could only ever return fewer rows, and
  /// `series_profile_aggregates._decodeStreams` already applies this policy.
  ProfileSeries? _decodeOrNull(DiveProfileSeriesRow row) {
    try {
      return decodeProfileSeriesRow(row);
    } on ProfileSeriesCodecException catch (e) {
      _log.warning('Skipping unreadable diveProfileSeries ${row.id}: $e');
      return null;
    }
  }
}
