import 'dart:math' as math;

import 'package:submersion/core/database/computer_serial_identity.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/dive_import/domain/dive_resync_failure.dart';
import 'package:submersion/features/dive_import/domain/resyncable_import_formats.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/source_diver.dart';
import 'package:submersion/features/universal_import/data/models/undecoded_dive_log.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/parser_registry.dart';
import 'package:submersion/features/universal_import/data/services/format_detector.dart';

/// What a lookup of a dive in its stored file was made from: the dive's
/// start and the primary source that names the file, as they stood when it
/// was read. A resync parses the file outside its write, so it compares this
/// inside the write (see [StoredSourceDiveFinder.basisNow]): a clock repair
/// or a source change that landed meanwhile, from this device or a sync,
/// would otherwise be overwritten by a parse matched to what came before it.
typedef ResyncBasis = ({
  int diveStart,
  int? diveEntryTime,
  String? sourceId,
  String? importedFileId,
  String? sourceFileFormat,
  String? sourceFileName,
  String? sourceDiverKey,
  String? sourceUuid,
  DateTime? recordedStart,
});

ResyncBasis _basisOf(Dive dive, DiveDataSourcesData? source) => (
  diveStart: dive.diveDateTime,
  diveEntryTime: dive.entryTime,
  sourceId: source?.id,
  importedFileId: source?.importedFileId,
  sourceFileFormat: source?.sourceFileFormat,
  sourceFileName: source?.sourceFileName,
  sourceDiverKey: source?.sourceDiverKey,
  sourceUuid: source?.sourceUuid,
  recordedStart: source?.entryTime,
);

/// What [StoredSourceDiveFinder.find] found: the dive as the original file
/// parses it now, or why it could not be found.
class StoredSourceLookup {
  final Map<String, dynamic>? parsedDive;
  final DiveResyncFailure? failure;

  /// What this lookup was made from, null for a dive that was not found.
  final ResyncBasis? basis;

  /// How far the dive's clock was moved from the file's by a whole-hour
  /// clock repair (Data Quality's shift, Settings > Fix dive times), to add
  /// to the file's times so a resync keeps the correction (issue #5523).
  /// Zero for a dive still on the file's clock.
  final Duration clockShift;

  /// Whether the dive's start no longer matches the file and was found by
  /// the start its source recorded instead: the diver moved it, so a resync
  /// treats it as set by hand even when no mark says so, as for a start
  /// corrected before marks were stored (issue #5523).
  final bool startSetByHand;

  const StoredSourceLookup.found(
    Map<String, dynamic> this.parsedDive, {
    this.clockShift = Duration.zero,
    this.startSetByHand = false,
    this.basis,
  }) : failure = null;
  const StoredSourceLookup.failed(DiveResyncFailure this.failure)
    : parsedDive = null,
      clockShift = Duration.zero,
      startSetByHand = false,
      basis = null;

  /// This lookup, made from [basis].
  StoredSourceLookup _madeFrom(ResyncBasis basis) => switch (parsedDive) {
    final parsed? => StoredSourceLookup.found(
      parsed,
      clockShift: clockShift,
      startSetByHand: startSetByHand,
      basis: basis,
    ),
    null => this,
  };

  /// [parsedDive] with its times on the dive's clock: moved by
  /// [clockShift], everything else as the file reads it.
  Map<String, dynamic>? get parsedDiveOnDiveClock {
    final parsed = parsedDive;
    if (parsed == null || clockShift == Duration.zero) return parsed;
    return {
      ...parsed,
      for (final key in _timeKeys)
        if (parsed[key] case final DateTime time) key: time.add(clockShift),
    };
  }

  /// The parse's wall-clock times; profile, events and switches are offsets
  /// from the start and move with it.
  static const _timeKeys = ['dateTime', 'entryTime', 'exitTime'];
}

/// Finds a file-imported dive inside the original file it came from (the
/// stored `imported_files` row its primary source names), parsed fresh.
///
/// Resync replays the result onto the dive (issue #478); the transmitter
/// slot matcher reads which slot each cylinder came from (issue #4347).
///
/// The stored file may be a multi-dive logbook, so the parsed dive that
/// matches is found by content, not by position, with the same [DiveMatcher]
/// scorer the import wizard flags duplicates with. A logbook shared by
/// several divers (MacDive, issue #1893) holds each buddy dive once per
/// diver and the copies score almost identically, so the source's stored
/// `sourceDiverKey` restricts the candidates; a source imported before that
/// key was stored is refused when more than one diver has a match (#1921).
///
/// The file is parsed with the [ImportOptions] the import built (#5521),
/// because some parsers read them: Ratio XML takes the computer model, serial
/// and dive number from the file name, FIT the dive name, and UDDF stamps the
/// source app.
///
/// A dive whose start was corrected after import is still found (issue
/// #5523): a start moved by hand leaves the primary source's recorded start
/// on the file's clock, and a whole-hour clock repair, which moves that
/// start too, leaves the file's dive a whole number of hours away.
///
/// A logbook can also hold one dive twice, as duplicate rows or as the same
/// dive from two computers, and both copies score alike. Among the matches
/// the copy whose source UUID, then computer serial, is the one the source
/// stored is preferred; copies nothing tells apart are refused rather than
/// picked by file order, since a resync replaces the profile and clears what
/// the wrong copy lacks (#5517).
class StoredSourceDiveFinder {
  StoredSourceDiveFinder({
    required this.db,
    ImportedFileRepository? importedFiles,
    ImportParser Function(ImportFormat)? parserFor,
  }) : importedFiles = importedFiles ?? ImportedFileRepository(),
       parserFor = parserFor ?? parserForFormat;

  final AppDatabase db;
  final ImportedFileRepository importedFiles;
  final ImportParser Function(ImportFormat) parserFor;
  static const _matcher = DiveMatcher();

  /// The largest clock error a whole-hour repair corrects: the whole span of
  /// UTC offsets, UTC-12 to UTC+14, so a computer set to any zone is found.
  static const _maxClockErrorHours = 26;

  /// How far from a whole number of hours the file's dive may sit, the
  /// tolerance the clock-offset finding is raised with.
  static const _wholeHourTolerance = Duration(minutes: 5);
  static final _log = LoggerService.forClass(StoredSourceDiveFinder);

  /// [diveId] as its stored file parses it now.
  Future<StoredSourceLookup> find(String diveId) async {
    final (dive, source) = await _diveAndPrimary(diveId);
    if (dive == null) {
      return const StoredSourceLookup.failed(DiveResyncFailure.diveMissing);
    }
    return (await _match(dive, source, null))._madeFrom(_basisOf(dive, source));
  }

  /// [diveId]'s [ResyncBasis] as it stands now, read as [find] reads it;
  /// null when the dive is gone. A resync reads it inside its write and
  /// compares it with its lookup's.
  static Future<ResyncBasis?> basisNow(AppDatabase db, String diveId) async {
    final (dive, source) = await _readDiveAndPrimary(db, diveId);
    return dive == null ? null : _basisOf(dive, source);
  }

  /// Whether [find] may say [diveId]'s start was set by hand, without
  /// reading its file: the start its primary source recorded is neither the
  /// dive's start nor its entry time, which an import records it from and
  /// the editor moves with the start. A preview of a dive with no mark asks
  /// this before parsing.
  Future<bool> startMayBeSetByHand(String diveId) async {
    final (dive, source) = await _diveAndPrimary(diveId);
    final recordedStart = source?.entryTime;
    if (dive == null || recordedStart == null) return false;
    return _startMovedOff(dive, recordedStart);
  }

  /// Whether [dive]'s start has moved off the [recordedStart] its primary
  /// source holds: it is neither the dive's start nor its entry time, the
  /// value an import records it from and the editor moves with the start.
  /// A parser fix moves the file, never the dive, so it never counts.
  static bool _startMovedOff(Dive dive, DateTime recordedStart) {
    // Seconds: the source's start is stored to the second.
    final recorded = recordedStart.millisecondsSinceEpoch ~/ 1000;
    return recorded != dive.diveDateTime ~/ 1000 &&
        (dive.entryTime == null || recorded != dive.entryTime! ~/ 1000);
  }

  /// [diveId]'s row and its primary source, either null when missing.
  Future<(Dive?, DiveDataSourcesData?)> _diveAndPrimary(String diveId) =>
      _readDiveAndPrimary(db, diveId);

  static Future<(Dive?, DiveDataSourcesData?)> _readDiveAndPrimary(
    AppDatabase db,
    String diveId,
  ) async {
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingleOrNull();
    if (dive == null) return (null, null);
    final source =
        await (db.select(db.diveDataSources)
              ..where((t) => t.diveId.equals(diveId))
              ..where((t) => t.isPrimary.equals(true))
              ..limit(1))
            .getSingleOrNull();
    return (dive, source);
  }

  /// Each of [diveIds] found in its stored file, keyed by dive id. The dives
  /// and their sources are read in two queries however many there are, and
  /// each file is read and parsed once however many of the dives it holds; a
  /// dive that cannot be found, or whose file fails to parse, is left out.
  Future<Map<String, Map<String, dynamic>>> findMany(
    Iterable<String> diveIds,
  ) async {
    final ids = diveIds.toSet();
    final found = <String, Map<String, dynamic>>{};
    if (ids.isEmpty) return found;

    final List<Dive> dives;
    final List<DiveDataSourcesData> sources;
    try {
      dives = await (db.select(db.dives)..where((t) => t.id.isIn(ids))).get();
      sources =
          await (db.select(db.diveDataSources)
                ..where((t) => t.diveId.isIn(ids))
                ..where((t) => t.isPrimary.equals(true)))
              .get();
    } catch (e, st) {
      _log.warning(
        'Could not look up the dives to find in their stored files',
        error: e,
        stackTrace: st,
      );
      return found;
    }
    // One primary per dive, as [find]'s limit(1) reads it.
    final sourceByDive = <String, DiveDataSourcesData>{};
    for (final source in sources) {
      sourceByDive.putIfAbsent(source.diveId, () => source);
    }

    final parsedFiles = <_ParseKey, Future<List<Map<String, dynamic>>?>>{};
    for (final dive in dives) {
      try {
        final lookup = await _match(dive, sourceByDive[dive.id], parsedFiles);
        if (lookup.parsedDive case final parsed?) found[dive.id] = parsed;
      } catch (e, st) {
        _log.warning(
          'Could not read the stored file of dive ${dive.id}',
          error: e,
          stackTrace: st,
        );
      }
    }
    return found;
  }

  /// [dive] found in the stored file its primary [source] names. With
  /// [parsedFiles], each file is parsed once per name it was imported under
  /// and a parse failure reads as a missing file; without it a parse failure
  /// is thrown, as resync reports.
  ///
  /// A dive whose log this device could not decode is refused: the rest of
  /// the file says less than the dive already holds from the device that
  /// decoded it (issue #4165).
  Future<StoredSourceLookup> _match(
    Dive dive,
    DiveDataSourcesData? source,
    Map<_ParseKey, Future<List<Map<String, dynamic>>?>>? parsedFiles,
  ) async {
    final lookup = await _matchInFile(dive, source, parsedFiles);
    return lookup.parsedDive?[UndecodedDiveLog.mapKey] == null
        ? lookup
        : const StoredSourceLookup.failed(DiveResyncFailure.unsupportedFormat);
  }

  Future<StoredSourceLookup> _matchInFile(
    Dive dive,
    DiveDataSourcesData? source,
    Map<_ParseKey, Future<List<Map<String, dynamic>>?>>? parsedFiles,
  ) async {
    final storedFileId = source?.importedFileId;
    if (source == null || storedFileId == null) {
      return const StoredSourceLookup.failed(DiveResyncFailure.noStoredFile);
    }

    final format = ImportFormat.values.asNameMap()[source.sourceFileFormat];
    if (format == null || !resyncableImportFormats.contains(format)) {
      return const StoredSourceLookup.failed(
        DiveResyncFailure.unsupportedFormat,
      );
    }

    Future<List<Map<String, dynamic>>?> parse() async {
      final file = await importedFiles.readFile(storedFileId);
      if (file == null) return null;
      final payload = await parserFor(format).parse(
        file.bytes,
        options: _importOptionsFor(
          file,
          format: format,
          sourceFileName: source.sourceFileName,
        ),
      );
      return payload.entitiesOf(ImportEntityType.dives);
    }

    final parsed = await (parsedFiles == null
        ? parse()
        : parsedFiles.putIfAbsent(
            // The name is part of the key: a parser that reads it can parse
            // the same bytes differently under another name.
            (storedFileId, format, source.sourceFileName),
            // A file that fails to parse is logged once and then reads as
            // missing for every dive it holds, not once per dive.
            () => parse().catchError((Object e, StackTrace st) {
              _log.warning(
                'Could not parse stored file $storedFileId',
                error: e,
                stackTrace: st,
              );
              return null;
            }),
          ));
    if (parsed == null) {
      return const StoredSourceLookup.failed(
        DiveResyncFailure.storedFileMissing,
      );
    }

    final storedDiverKey = source.sourceDiverKey;
    final ofDiver = [
      for (final candidate in parsed)
        if (storedDiverKey == null ||
            candidate[SourceDiver.mapKey] == storedDiverKey)
          candidate,
    ];
    // A file that still holds the UUID the source stored names its dive by
    // it: any other dive, however well it matches, is a different one. A
    // clock repair can move this dive onto the start the file gives the
    // next, and that dive must not be taken for it. The UUIDs come from the
    // file itself, so they are the same on every parse; a UUID the file no
    // longer holds (a parser that changed its scheme) narrows nothing.
    final storedUuid = source.sourceUuid;
    final candidates =
        storedUuid == null ||
            storedUuid.isEmpty ||
            !ofDiver.any((c) => c['sourceUuid'] == storedUuid)
        ? ofDiver
        : [
            for (final c in ofDiver)
              if (c['sourceUuid'] == storedUuid) c,
          ];

    final diveStart = wallClockUtcFromMillis(dive.diveDateTime);
    final atDiveStart = _matchAt(candidates, dive, source, diveStart);
    // A start the diver moved: the source's window still reads the file's
    // clock, and the dive keeps the diver's start. Taken only when the start
    // did move and it matches better than the dive's own, so a start nudged
    // within the matcher's window is kept too.
    final recordedStart = source.entryTime;
    final atRecordedStart =
        recordedStart == null || !_startMovedOff(dive, recordedStart)
        ? null
        : _matchAt(candidates, dive, source, recordedStart, byEntryTime: true);
    if (atRecordedStart?.lookup.parsedDive case final parsed?
        when atDiveStart == null ||
            atRecordedStart!.score > atDiveStart.score) {
      return StoredSourceLookup.found(parsed, startSetByHand: true);
    }
    if ((atDiveStart ?? atRecordedStart)?.lookup case final lookup?) {
      return lookup;
    }
    return _matchWholeHoursAway(candidates, dive, source, diveStart);
  }

  /// The candidate that matches [dive] started at [start] with its score,
  /// or null when none does. Failed with ambiguousDiver when divers' copies
  /// both match, and with ambiguousCopy when copies of the dive tie and
  /// nothing [source] recorded tells them apart (#5517). [byEntryTime]
  /// compares each candidate's entry time, falling back to its start: the
  /// value an import records as the source's start.
  ({StoredSourceLookup lookup, double score})? _matchAt(
    List<Map<String, dynamic>> candidates,
    Dive dive,
    DiveDataSourcesData source,
    DateTime start, {
    bool byEntryTime = false,
  }) {
    // Every probable match with its score, in file order.
    final matches = <({Map<String, dynamic> dive, double score})>[];
    for (final candidate in candidates) {
      final score = _score(
        candidate,
        dive,
        start,
        candidateStart: byEntryTime
            ? (candidate['entryTime'] ?? candidate['dateTime']) as DateTime?
            : null,
      );
      if (score == null || !_matcher.isProbableDuplicate(score)) continue;
      matches.add((dive: candidate, score: score));
    }
    if (matches.isEmpty) return null;

    final own = _ownCopies(matches, (m) => m.dive, source);
    final bestScore = own.map((m) => m.score).reduce(math.max);
    // Every diver with a copy left. With a stored key every candidate is
    // already the same diver's, so this can only exceed one entry for a
    // source that predates the key, and then only when its UUID or serial
    // did not already name one diver's copy.
    final matchingDivers = {
      for (final m in own) m.dive[SourceDiver.mapKey] as String?,
    };
    if (matchingDivers.length > 1) {
      return (
        lookup: const StoredSourceLookup.failed(
          DiveResyncFailure.ambiguousDiver,
        ),
        score: bestScore,
      );
    }
    final best = [
      for (final m in own)
        if (m.score == bestScore) m.dive,
    ];
    // The scorer is coarse (time within 5 minutes, depth within 10%,
    // duration within 3 minutes all score full), so two copies of one dive
    // tie at 1.0 and the first in the file would win every time.
    if (best.length > 1) {
      return (
        lookup: const StoredSourceLookup.failed(
          DiveResyncFailure.ambiguousCopy,
        ),
        score: bestScore,
      );
    }
    return (lookup: StoredSourceLookup.found(best.single), score: bestScore);
  }

  /// The one candidate that matches [dive] once its clock is moved back by a
  /// whole number of hours, the shift a clock repair makes to the dive and
  /// its source together. Two such candidates are refused rather than
  /// guessed between: a day of similar dives can put two of them each a
  /// whole number of hours away.
  StoredSourceLookup _matchWholeHoursAway(
    List<Map<String, dynamic>> candidates,
    Dive dive,
    DiveDataSourcesData source,
    DateTime diveStart,
  ) {
    final matches = <({Map<String, dynamic> candidate, Duration shift})>[];
    for (final candidate in candidates) {
      final candidateTime = candidate['dateTime'] as DateTime?;
      if (candidateTime == null) continue;
      final offset = diveStart.difference(candidateTime);
      final hours = (offset.inSeconds / Duration.secondsPerHour).round();
      if (hours == 0 || hours.abs() > _maxClockErrorHours) continue;
      final shift = Duration(hours: hours);
      if ((offset - shift).abs() > _wholeHourTolerance) continue;
      final score = _score(candidate, dive, diveStart.subtract(shift));
      if (score == null || !_matcher.isProbableDuplicate(score)) continue;
      matches.add((candidate: candidate, shift: shift));
    }

    if (matches.isEmpty) {
      return const StoredSourceLookup.failed(DiveResyncFailure.noMatchingDive);
    }
    // A copy of the dive the file holds twice is still named by what the
    // source recorded about it (#5517).
    final own = _ownCopies(matches, (m) => m.candidate, source);
    final divers = {
      for (final m in own) m.candidate[SourceDiver.mapKey] as String?,
    };
    if (divers.length > 1) {
      return const StoredSourceLookup.failed(DiveResyncFailure.ambiguousDiver);
    }
    if (own.length > 1) {
      return const StoredSourceLookup.failed(DiveResyncFailure.noMatchingDive);
    }
    final match = own.single;
    return StoredSourceLookup.found(match.candidate, clockShift: match.shift);
  }

  /// How well [candidate] matches [dive] started at [start], or null for a
  /// candidate with no start to compare. [candidateStart] stands in for the
  /// candidate's own `dateTime`.
  ///
  /// Scoring quirk worth knowing before touching thresholds: maxDepth
  /// carries 30% of the weight, so a parser fix to a depth bug (the classic
  /// ft/m conversion) can itself push the score under the 0.70 threshold and
  /// refuse the resync it exists to deliver. The duration weight is the only
  /// margin left for that, so both sides of it must measure the same
  /// quantity: the candidate's total time (`runtime`, else the `duration` the
  /// parsers that fill only that one emit) against the dive's own total time.
  /// `dives.bottomTime` is profile-derived and excludes the ascent and its
  /// shallow stops, so scoring a total time against it spends the margin on a
  /// difference that is not a disagreement. It is still the fallback, because
  /// a dive imported before `runtime` was filled has nothing else.
  double? _score(
    Map<String, dynamic> candidate,
    Dive dive,
    DateTime start, {
    DateTime? candidateStart,
  }) {
    final candidateTime = candidateStart ?? candidate['dateTime'] as DateTime?;
    if (candidateTime == null) return null;
    final candidateDepth = (candidate['maxDepth'] as num?)?.toDouble() ?? 0.0;
    final candidateDuration =
        ((candidate['runtime'] ?? candidate['duration']) as Duration?)
            ?.inSeconds ??
        0;
    return _matcher.calculateMatchScore(
      wearableStartTime: candidateTime,
      wearableMaxDepth: candidateDepth,
      wearableDurationSeconds: candidateDuration,
      existingStartTime: start,
      existingMaxDepth: dive.maxDepth ?? 0.0,
      existingDurationSeconds: dive.runtime ?? dive.bottomTime ?? 0,
    );
  }

  /// The [matches] that [source] recorded as its own: narrowed to the ones
  /// whose parsed dive carries its source UUID, then within those to its
  /// computer serial under the shared serial identity (normalized, and a
  /// Shearwater's hex and decimal forms as one; see
  /// `computer_serial_identity.dart`). A value no match carries narrows
  /// nothing, so a parser that stopped emitting it (or a source that never
  /// stored it) falls back to them all. Identity only chooses among dives
  /// that already match by content: it never makes a different dive match
  /// (#5517).
  static List<T> _ownCopies<T>(
    List<T> matches,
    Map<String, dynamic> Function(T) diveOf,
    DiveDataSourcesData source,
  ) {
    var own = matches;
    final storedUuid = source.sourceUuid;
    if (storedUuid != null && storedUuid.isNotEmpty) {
      own = _narrowed(own, (m) => diveOf(m)['sourceUuid'] == storedUuid);
    }
    return _narrowed(
      own,
      (m) => computerSerialsMatch(
        source.computerSerial,
        diveOf(m)['diveComputerSerial'] as String?,
        shearwater: shearwaterPair(
          modelA: source.computerModel,
          modelB: diveOf(m)['diveComputerModel'] as String?,
        ),
      ),
    );
  }

  /// The items of [own] that [isOwn], or all of [own] when none is.
  static List<T> _narrowed<T>(List<T> own, bool Function(T) isOwn) {
    final narrowed = [
      for (final m in own)
        if (isOwn(m)) m,
    ];
    return narrowed.isEmpty ? own : narrowed;
  }

  /// The [ImportOptions] the import parsed [file] with (issue #5521).
  ///
  /// The name is the one this dive's source was imported under, which is the
  /// name the import handed the parser; the stored row's own name is only a
  /// fallback, because the row is shared by every import of the same bytes
  /// and keeps the first name. The source app is not stored, so it is
  /// detected from the bytes as the import detected it, with the import's
  /// fallback when nothing is recognised.
  static ImportOptions _importOptionsFor(
    StoredImportedFile file, {
    required ImportFormat format,
    required String? sourceFileName,
  }) => ImportOptions(
    sourceApp:
        const FormatDetector().detect(file.bytes).sourceApp ??
        SourceApp.generic,
    format: format,
    fileName: sourceFileName ?? file.fileName,
  );
}

/// One parse of a stored file: the bytes, the parser, and the name the parser
/// is told.
typedef _ParseKey = (String storedFileId, ImportFormat format, String? name);
