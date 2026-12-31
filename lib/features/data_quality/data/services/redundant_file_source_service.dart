import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/computer_serial_identity.dart';
import 'package:submersion/core/database/imported_computer_identity.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/services/dive_source_removal_service.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';

/// A file source the cleanup can remove without losing anything (issue
/// #4574): the dive keeps a downloaded recording of the same computer with
/// its own profile, and the file source owns nothing that recording lacks.
class RedundantFileSource {
  const RedundantFileSource({
    required this.diveId,
    required this.sourceId,
    required this.keptSourceId,
    required this.findingIds,
    this.serialToCarry,
  });

  final String diveId;
  final String sourceId;

  /// The downloaded source that stays.
  final String keptSourceId;

  /// The open conflict findings about [sourceId], resolved by its removal.
  final List<String> findingIds;

  /// The computer's serial, known only to the file source: written to the
  /// kept source before the file source goes.
  final String? serialToCarry;
}

/// What a cleanup run did.
class RedundantFileSourceResult {
  const RedundantFileSourceResult({
    required this.removed,
    required this.failed,
    required this.operationId,
    required this.diveIds,
    required this.findingIds,
    this.sources = const [],
  });

  final int removed;
  final int failed;

  /// The sources the run removed, for the pages that show them to re-read.
  final List<RedundantFileSource> sources;

  /// The run's one change log entry, which a revert undoes whole.
  final String? operationId;
  final List<String> diveIds;

  /// The findings the run resolved, for Undo to reopen.
  final List<String> findingIds;
}

/// Finds and removes file sources that only repeat a downloaded recording
/// of the same computer (issue #4574). Older UDDF exports wrote the bottom
/// time as the dive's runtime (#4181), so such a source raises a "Conflicting
/// sources" finding although the recording itself agrees. A source is only
/// removed when all of these hold:
///
/// - it is not the primary source and carries no raw data;
/// - the dive has a downloaded source (with raw data) of the same computer
///   model that has a profile of its own;
/// - it owns no profile, tank, pressure series, event or gas switch, and
///   does not share a computer with another source (the removal could not
///   tell their rows apart).
///
/// A serial number only the file source knows is carried over first. Every
/// removal runs under one change log operation, so one revert restores all.
class RedundantFileSourceService {
  RedundantFileSourceService({
    QualityFindingsRepository? findings,
    DiveSourceRemovalService? removal,
  }) : _findings = findings ?? QualityFindingsRepository(),
       _removal = removal ?? DiveSourceRemovalService();

  final QualityFindingsRepository _findings;
  final DiveSourceRemovalService _removal;
  final _sync = SyncRepository();
  static const _log = LoggerService('RedundantFileSourceService');

  AppDatabase get _db => DatabaseService.instance.database;

  /// The open conflict findings that name a non-primary source.
  static List<QualityFinding> candidatesIn(Iterable<QualityFinding> shown) => [
    for (final f in shown)
      if (f.detectorId == 'source_conflict' &&
          f.status == QualityStatus.open &&
          f.params['sourceId'] is String)
        f,
  ];

  /// Every file source the cleanup could find redundant, as (dive, source),
  /// on a dive of [diverId] (every dive when null), and of [diveIds] when
  /// given: not primary, without raw data or a profile of its own, from a
  /// file by the rule [_DiveRows] applies, on a dive that also holds a
  /// source with raw data and a profile. It finds them whether or not a
  /// finding names them: an identical copy of a download raises no
  /// Conflicting sources finding (the detector reports one recording once).
  /// The query narrows by those columns, so a large library hands the
  /// per-dive checks only the few dives that could qualify. Only ids are
  /// read.
  Future<List<(String, String)>> fileSourcesBesideDownloads({
    String? diverId,
    Set<String>? diveIds,
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT s.dive_id AS dive_id, s.id AS source_id '
          'FROM dive_data_sources s JOIN dives d ON d.id = s.dive_id '
          'WHERE s.is_primary = 0 AND s.raw_data IS NULL '
          '${diverId == null ? '' : 'AND d.diver_id = ?1 '}'
          "AND (s.source_format IS NULL OR s.source_format <> 'dive_computer') "
          'AND (s.imported_file_id IS NOT NULL '
          "OR TRIM(COALESCE(s.source_file_name, '')) <> '' "
          'OR (s.source_file_format IS NOT NULL '
          "AND s.source_file_format <> 'healthkit')) "
          'AND NOT EXISTS (SELECT 1 FROM dive_profile_series p '
          'WHERE p.source_id = s.id) '
          'AND EXISTS (SELECT 1 FROM dive_data_sources o '
          'WHERE o.dive_id = s.dive_id AND o.id <> s.id '
          'AND o.raw_data IS NOT NULL '
          'AND EXISTS (SELECT 1 FROM dive_profile_series q '
          'WHERE q.source_id = o.id))',
          variables: [if (diverId != null) Variable.withString(diverId)],
          readsFrom: {_db.diveDataSources, _db.dives, _db.diveProfileSeries},
        )
        .get();
    return [
      for (final r in rows)
        if (diveIds == null || diveIds.contains(r.read<String>('dive_id')))
          (r.read<String>('dive_id'), r.read<String>('source_id')),
    ];
  }

  /// The sources among [candidates], and among [others] (dive, source) pairs
  /// no finding names, that the cleanup may remove. [onProgress] counts the
  /// dives read so far.
  Future<List<RedundantFileSource>> previewAll(
    Iterable<QualityFinding> candidates, {
    Iterable<(String, String)> others = const [],
    void Function(int done, int total)? onProgress,
  }) async {
    // Dive -> source -> the findings that name it.
    final byDive = <String, Map<String, List<String>>>{};
    for (final f in candidates) {
      final sourceId = f.params['sourceId'];
      if (sourceId is! String) continue;
      ((byDive[f.diveId] ??= {})[sourceId] ??= []).add(f.id);
    }
    for (final (diveId, sourceId) in others) {
      (byDive[diveId] ??= {})[sourceId] ??= [];
    }
    final out = <RedundantFileSource>[];
    var done = 0;
    for (final MapEntry(key: diveId, value: sources) in byDive.entries) {
      onProgress?.call(done++, byDive.length);
      final dive = await _DiveRows.load(_db, diveId);
      for (final MapEntry(key: sourceId, value: findingIds)
          in sources.entries) {
        final found = dive.redundant(sourceId, findingIds);
        if (found != null && !await _takesRows(found)) out.add(found);
      }
    }
    onProgress?.call(byDive.length, byDive.length);
    return out;
  }

  Future<bool> _takesRows(RedundantFileSource r) =>
      _removal.takesRows(diveId: r.diveId, sourceId: r.sourceId);

  /// Removes every source of [preview] in one change log operation.
  Future<RedundantFileSourceResult> removeAll(
    List<RedundantFileSource> preview, {
    void Function(int done, int total)? onProgress,
  }) async {
    final byKey = {for (final r in preview) (r.diveId, r.sourceId): r};
    final result = await _removal.removeAll(
      [for (final r in preview) (diveId: r.diveId, sourceId: r.sourceId)],
      onProgress: onProgress,
      beforeEach: (diveId, sourceId) async {
        // Rows synced or edited since the preview may have given the source
        // something of its own, or changed which download stays: judged
        // again inside the removal's transaction, it is skipped (counted as
        // failed) if no longer redundant, and the serial goes to the
        // download that stays now.
        final current = await _DiveRows.load(_db, diveId);
        final r = current.redundant(
          sourceId,
          byKey[(diveId, sourceId)]!.findingIds,
        );
        if (r == null || await _takesRows(r)) {
          throw StateError('source $sourceId is no longer redundant');
        }
        final serial = r.serialToCarry;
        if (serial == null) return;
        final now = DateTime.now().millisecondsSinceEpoch;
        await (_db.update(_db.diveDataSources)
              ..where((t) => t.id.equals(r.keptSourceId)))
            .write(DiveDataSourcesCompanion(computerSerial: Value(serial)));
        await _sync.markRecordPending(
          entityType: 'diveDataSources',
          recordId: r.keptSourceId,
          localUpdatedAt: now,
        );
      },
    );
    final removed = [
      for (final r in result.removed) byKey[(r.diveId, r.sourceId)]!,
    ];
    final findingIds = [for (final r in removed) ...r.findingIds];
    final diveIds = {for (final r in removed) r.diveId}.toList();
    if (removed.isNotEmpty) {
      // The removals have landed; a failure to mark their findings must not
      // read as a failed run. The rescan settles them either way.
      try {
        await _findings.resolveAll(findingIds);
      } catch (error, stackTrace) {
        _log.warning(
          'Could not resolve the removed sources\' findings',
          error: error,
          stackTrace: stackTrace,
        );
      }
      scheduleQualityScan(diveIds);
      scheduleSensorSummaryRefresh(diveIds, force: true);
      scheduleDerivedMetricsRefresh(diveIds, force: true);
    }
    return RedundantFileSourceResult(
      removed: removed.length,
      failed: result.failed,
      operationId: result.operationId,
      diveIds: diveIds,
      findingIds: findingIds,
      sources: removed,
    );
  }
}

/// The columns of one data source the redundancy rules read: never its raw
/// download, only whether it has one.
class _SourceRow {
  const _SourceRow({
    required this.id,
    required this.diveId,
    required this.isPrimary,
    required this.hasRawData,
    required this.computerId,
    required this.computerModel,
    required this.computerSerial,
    required this.sourceFormat,
    required this.sourceFileName,
    required this.sourceFileFormat,
    required this.importedFileId,
  });

  final String id;
  final String diveId;
  final bool isPrimary;
  final bool hasRawData;
  final String? computerId;
  final String? computerModel;
  final String? computerSerial;
  final String? sourceFormat;
  final String? sourceFileName;
  final String? sourceFileFormat;
  final String? importedFileId;
}

/// The rows of one dive the redundancy rules read. Only ids and owners are
/// selected: the sample and raw-data blobs of a candidate dive are never
/// loaded, in the preview or inside each removal's transaction.
class _DiveRows {
  _DiveRows({
    required this.sources,
    required this.profileSourceIds,
    required this.tankSourceIds,
    required this.pressureSourceIds,
    required this.eventComputerIds,
    required this.switchComputerIds,
  });

  final List<_SourceRow> sources;
  final Set<String?> profileSourceIds;
  final Set<String?> tankSourceIds;
  final Set<String?> pressureSourceIds;
  final Set<String?> eventComputerIds;
  final Set<String?> switchComputerIds;

  static Future<_DiveRows> load(AppDatabase db, String diveId) async {
    final ds = db.diveDataSources;
    final hasRaw = ds.rawData.isNotNull();
    final sourceRows =
        await (db.selectOnly(ds)
              ..addColumns([
                ds.id,
                ds.diveId,
                ds.isPrimary,
                hasRaw,
                ds.computerId,
                ds.computerModel,
                ds.computerSerial,
                ds.sourceFormat,
                ds.sourceFileName,
                ds.sourceFileFormat,
                ds.importedFileId,
              ])
              ..where(ds.diveId.equals(diveId)))
            .get();
    Future<Set<String?>> column<T extends Table>(
      TableInfo<T, dynamic> table,
      GeneratedColumn<String> owner,
      GeneratedColumn<String> dive,
    ) async => {
      for (final row
          in await (db.selectOnly(table)
                ..addColumns([owner])
                ..where(dive.equals(diveId)))
              .get())
        row.read(owner),
    };
    final profiles = db.diveProfileSeries;
    final tanks = db.diveTanks;
    final pressures = db.tankPressureSeries;
    final events = db.diveProfileEvents;
    final switches = db.gasSwitches;
    return _DiveRows(
      sources: [
        for (final r in sourceRows)
          _SourceRow(
            id: r.read(ds.id)!,
            diveId: r.read(ds.diveId)!,
            isPrimary: r.read(ds.isPrimary) ?? false,
            hasRawData: r.read(hasRaw) ?? false,
            computerId: r.read(ds.computerId),
            computerModel: r.read(ds.computerModel),
            computerSerial: r.read(ds.computerSerial),
            sourceFormat: r.read(ds.sourceFormat),
            sourceFileName: r.read(ds.sourceFileName),
            sourceFileFormat: r.read(ds.sourceFileFormat),
            importedFileId: r.read(ds.importedFileId),
          ),
      ],
      profileSourceIds: await column(
        profiles,
        profiles.sourceId,
        profiles.diveId,
      ),
      tankSourceIds: await column(tanks, tanks.sourceId, tanks.diveId),
      pressureSourceIds: await column(
        pressures,
        pressures.sourceId,
        pressures.diveId,
      ),
      eventComputerIds: await column(events, events.computerId, events.diveId),
      switchComputerIds: await column(
        switches,
        switches.computerId,
        switches.diveId,
      ),
    );
  }

  /// Whether [a] and [b] name one model, by the shared rule
  /// ([sameComputerModel]: alike, or one adds a vendor, as a download's
  /// "Shearwater Perdix 2" or "Heinrichs Weikamp OSTC 3" beside a file's
  /// "Perdix 2" or "OSTC 3"). The shorter name must also hold a letter, so a
  /// lone "2" matches nothing.
  static bool _sameModel(String? a, String? b) {
    if (!sameComputerModel(a, b)) return false;
    final left = normalizeComputerIdentityPart(a);
    final right = normalizeComputerIdentityPart(b);
    final bare = left.length < right.length ? left : right;
    return RegExp('[a-z]').hasMatch(bare);
  }

  /// Whether [s] came from an imported logbook file: a manual entry, a
  /// HealthKit sample set or a download restored from a backup without its
  /// raw data is not one.
  static bool _fromFile(_SourceRow s) {
    if (s.sourceFormat == 'dive_computer') return false;
    if (s.importedFileId != null || !_blank(s.sourceFileName)) return true;
    final format = s.sourceFileFormat;
    return format != null && format != 'healthkit';
  }

  static bool _blank(String? s) => s == null || s.trim().isEmpty;

  /// A file's [serial] in the form a download of [model] stores it, for the
  /// download's row: a Shearwater's as the uppercase hex the computer shows
  /// ([canonicalDownloadedSerial]). A file keeps a Shearwater serial as hex
  /// text, so eight hex characters are uppercased and never read as the
  /// decimal a download reports; any other serial is kept as written.
  static String? _asDownloadSerial(String? serial, String? model) {
    if (serial == null) return null;
    if (isShearwaterFamily(model: model) &&
        RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(serial)) {
      return serial.toUpperCase();
    }
    return serial;
  }

  RedundantFileSource? redundant(String sourceId, List<String> findingIds) {
    final file = sources.where((s) => s.id == sourceId).firstOrNull;
    if (file == null || file.isPrimary || file.hasRawData || !_fromFile(file)) {
      return null;
    }
    if (normalizeComputerIdentityPart(file.computerModel).isEmpty) return null;
    if (profileSourceIds.contains(file.id) ||
        tankSourceIds.contains(file.id) ||
        pressureSourceIds.contains(file.id)) {
      return null;
    }
    // A download of another unit of the same model (a backup computer)
    // is not this recording: a pair whose serials are both known must
    // agree, and the download of the file's own serial is preferred.
    final serial = _blank(file.computerSerial)
        ? null
        : file.computerSerial!.trim();
    // A Shearwater's serial is hex in a file and decimal in a download.
    bool sameSerial(_SourceRow s) => computerSerialsMatch(
      serial,
      s.computerSerial,
      shearwater: shearwaterPair(
        modelA: file.computerModel,
        modelB: s.computerModel,
      ),
    );
    final downloads = sources
        .where(
          (s) =>
              s.id != file.id &&
              s.hasRawData &&
              _sameModel(s.computerModel, file.computerModel) &&
              profileSourceIds.contains(s.id),
        )
        .toList();
    // Without a serial to choose by, the downloads must all name one unit:
    // two of the model with different serials, or with none to compare,
    // may be two computers, and the file could repeat either one.
    final oneUnit =
        downloads.length == 1 ||
        (downloads.isNotEmpty &&
            downloads.every((s) => !_blank(s.computerSerial)) &&
            downloads.every(
              (s) => computerSerialsMatch(
                downloads.first.computerSerial,
                s.computerSerial,
                shearwater: shearwaterPair(
                  modelA: downloads.first.computerModel,
                  modelB: s.computerModel,
                ),
              ),
            ));
    final _SourceRow? kept;
    if (serial == null) {
      kept = oneUnit ? downloads.first : null;
    } else if (downloads.firstWhereOrNull(sameSerial) case final own?) {
      kept = own;
    } else if (downloads.any((s) => !_blank(s.computerSerial))) {
      // Another unit of the model was downloaded and the file's own was
      // not: a download without a serial may be either, so the file's
      // serial cannot be carried to it and the file stays.
      kept = null;
    } else {
      // Only downloads without a serial: the file's serial goes to one,
      // so there must be just the one.
      kept = downloads.length == 1 ? downloads.first : null;
    }
    if (kept == null) return null;
    final computerId = file.computerId;
    if (computerId != null &&
        (sources.any((s) => s.id != file.id && s.computerId == computerId) ||
            eventComputerIds.contains(computerId) ||
            switchComputerIds.contains(computerId))) {
      return null;
    }
    return RedundantFileSource(
      diveId: file.diveId,
      sourceId: file.id,
      keptSourceId: kept.id,
      findingIds: findingIds,
      serialToCarry: _blank(kept.computerSerial)
          ? _asDownloadSerial(serial, kept.computerModel)
          : null,
    );
  }
}
