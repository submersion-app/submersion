import 'dart:async';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';
import 'package:submersion/features/weather/data/services/weather_write_refresh.dart';
import 'package:submersion/features/weather/domain/entities/weather_data.dart';

/// How far along a bulk conditions run is.
class BulkConditionsProgress {
  const BulkConditionsProgress({required this.completed, required this.total});

  final int completed;
  final int total;
}

/// What a bulk conditions run did.
///
/// Every candidate dive lands in exactly one bucket, so
/// `filled + unavailable + unreached + unchanged + changedMeanwhile` is the
/// number of dives processed. A cancelled run processes fewer dives than it had
/// candidates.
class BulkConditionsResult {
  const BulkConditionsResult({
    required this.filled,
    required this.unavailable,
    this.unreached = 0,
    required this.unchanged,
    this.changedMeanwhile = 0,
    required this.total,
    required this.cancelled,
    this.retryIds = const {},
  });

  /// Dives that received at least one value.
  final int filled;

  /// Dives whose place and date the archive had nothing for, or never
  /// answered about when the run does not count those as [unreached].
  final int unavailable;

  /// Dives whose request failed: no connection, no answer in time, or a
  /// server that was busy. [BulkConditionsService.run] counts them as
  /// [unavailable]: their gaps stay, and the next run asks again.
  final int unreached;

  /// Dives the archive answered for, but with nothing that fit a gap.
  final int unchanged;

  /// Dives left as they were because their place, time or weather changed
  /// after the diver was asked about them. [BulkConditionsService.run] does
  /// not tell them from [unchanged]: their gaps stay, and the next run fills
  /// them.
  final int changedMeanwhile;

  /// Candidates found at the start of the run.
  final int total;

  final bool cancelled;

  /// The dives worth another run: the [unreached] ones, and after a cancel
  /// those it did not come to. Empty for a run that does not track them.
  final Set<String> retryIds;

  int get processed =>
      filled + unavailable + unreached + unchanged + changedMeanwhile;
}

/// Key for the one-response-per-place-per-day cache.
///
/// Coordinates are rounded to about a metre before keying: two dives at the
/// same site carry byte-identical coordinates, and rounding keeps floating
/// point noise from splitting them into two requests.
typedef _FetchKey = ({String date, String latitude, String longitude});

/// Fills missing conditions from the historical weather archive, across the
/// whole logbook or for a chosen set of dives.
///
/// Never overwrites anything: each dive is written through
/// [DiveRepository.fillDiveConditions], which leaves populated columns out of
/// the UPDATE entirely.
class BulkConditionsService {
  BulkConditionsService({
    required DiveRepository diveRepository,
    required WeatherService weatherService,
    this.requestDelay = const Duration(milliseconds: 150),
    this.countSettleDelay = const Duration(milliseconds: 300),
    this.requestTimeout = const Duration(seconds: 30),
  }) : _diveRepository = diveRepository,
       _weatherService = weatherService;

  final DiveRepository _diveRepository;
  final WeatherService _weatherService;

  /// Paced between requests so a large logbook does not trip the archive's
  /// rate limit. Only applied when a request actually goes out; dives served
  /// from the cache are not delayed.
  final Duration requestDelay;

  /// How long [run] and [refetch] wait for one request before going on
  /// without its dives. Their dialog stays until the run has stopped, so a
  /// connection that went dead must not hold it.
  final Duration requestTimeout;

  /// How many dives a run would attempt, among [diveIds] when given. Does not
  /// contact the network, and counts in the database rather than
  /// materialising the candidate list: the confirm dialog wants the number,
  /// not the dives.
  Future<int> countCandidates({String? diverId, Set<String>? diveIds}) =>
      _diveRepository.countDivesNeedingConditions(
        diverId: diverId,
        diveIds: diveIds,
      );

  /// How long [watchCandidateCount] waits for writes to settle before it
  /// counts again: a run writes one dive at a time, and a sync lands many.
  final Duration countSettleDelay;

  /// [countCandidates] among [diveIds], once at listen and again once writes
  /// that could change it settle, such as a fetch filling gaps or a site
  /// match giving a dive a location. Drives the import summary's row (#5336).
  ///
  /// A failed count arrives as an error event and the stream carries on, so
  /// the next write that settles counts again. Built from stream operators
  /// rather than an `async*` loop: cancelling a generator parked in
  /// `await for` waits for the next write before it lets go.
  Stream<int> watchCandidateCount({Set<String>? diveIds}) {
    final settled = _diveRepository.watchConditionsInputs().debounce(
      countSettleDelay,
    );
    final ticks = Stream<void>.multi((controller) {
      controller.add(null);
      controller.addStream(settled).whenComplete(controller.close);
    });
    return ticks.asyncMap((_) => countCandidates(diveIds: diveIds));
  }

  /// How many dives, among [diveIds] when given, are missing conditions but
  /// have no site coordinates and no GPS fix, so a run will skip them. Does
  /// not contact the network.
  Future<int> countWithoutLocation({String? diverId, Set<String>? diveIds}) =>
      _diveRepository.countDivesMissingConditionsWithoutLocation(
        diverId: diverId,
        diveIds: diveIds,
      );

  /// How many of [diveIds] are logged dives, which is what a selection's
  /// confirm text counts against: planned dives are never fetched for.
  Future<int> countLogged(Set<String> diveIds) =>
      _diveRepository.countLoggedDives(diveIds);

  /// Fetches and fills conditions for every dive that still has a gap, or
  /// only for those among [diveIds] when given.
  ///
  /// [onProgress] fires once per dive processed. [isCancelled] is polled
  /// before each dive; a cancelled run keeps everything it has already
  /// written and reports `cancelled: true`. A request that stalled or failed
  /// counts as unavailable.
  ///
  /// A [requestTimeout] marks a run nobody watches, and holds in place of
  /// [BulkConditionsService.requestTimeout]: the dives of a request that
  /// stalled or failed are then in no bucket, and after [_maxFailuresInARow]
  /// of them the run ends as a cancelled one, since the connection answers
  /// nobody.
  ///
  /// [isWanted] is asked before each dive's request, for a run that outlives
  /// the choice it was started by. A dive it turns down is passed over, as is
  /// one deleted or filled since the run began, and a dive that moved is
  /// asked for where it is now. Those passed over are in no bucket.
  ///
  /// A dive whose place or entry time changed while its weather was fetched
  /// is left alone, also when its site only got other coordinates: the
  /// weather is not that of its new place.
  ///
  /// With [operationId], each write is filed under that change-log operation,
  /// reopened for the write alone: what the diver saves while a request is
  /// out stays their own. Without it a write is the diver's.
  Future<BulkConditionsResult> run({
    String? diverId,
    Set<String>? diveIds,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
    Duration? requestTimeout,
    String? operationId,
    Future<bool> Function(String diveId)? isWanted,
  }) async {
    final unwatched = requestTimeout != null;
    final candidates = await _diveRepository.getDivesNeedingConditions(
      diverId: diverId,
      diveIds: diveIds,
    );

    final written = <String>{};
    var unavailable = 0;
    var unchanged = 0;
    void report() => onProgress?.call(
      BulkConditionsProgress(
        completed: written.length + unavailable + unchanged,
        total: candidates.length,
      ),
    );

    final cancelled = await _fetchEach(
      candidates,
      isCancelled: isCancelled,
      requestTimeout: requestTimeout ?? this.requestTimeout,
      maxFailuresInARow: unwatched ? _maxFailuresInARow : null,
      recheck: isWanted == null
          ? null
          : (candidate) async {
              if (!await isWanted(candidate.id)) return null;
              final now = await _diveRepository.getDivesNeedingConditions(
                diveIds: {candidate.id},
              );
              return now.firstOrNull;
            },
      onUnreached: unwatched
          ? null
          : (_) {
              unavailable++;
              report();
            },
      onEach: (candidate, weather) async {
        if (weather == null) {
          unavailable++;
        } else {
          Future<bool> write() => _diveRepository.fillDiveConditions(
            candidate.id,
            fetchedFor: (
              siteId: candidate.siteId,
              entryTime: candidate.dateTime,
            ),
            place: (
              latitude: candidate.latitude,
              longitude: candidate.longitude,
            ),
            windSpeed: weather.windSpeed,
            windDirection: weather.windDirection,
            cloudCover: weather.cloudCover,
            precipitation: weather.precipitation,
            humidity: weather.humidity,
            weatherCode: weather.weatherCode,
            airTemp: weather.airTemp,
            surfacePressure: weather.surfacePressure,
            source: WeatherSource.openMeteo,
            fetchedAt: DateTime.now(),
          );
          if (await _fileUnder(operationId, write)) {
            written.add(candidate.id);
          } else {
            unchanged++;
          }
        }

        report();
      },
    ).whenComplete(() => refreshAfterWeatherWrite(written));

    return BulkConditionsResult(
      filled: written.length,
      unavailable: unavailable,
      unchanged: unchanged,
      total: candidates.length,
      cancelled: cancelled,
    );
  }

  /// How many of [diveIds] hold weather a fetch gave them, which [refetch]
  /// would replace. Does not contact the network.
  Future<int> countFetched(Set<String> diveIds) async =>
      (await _diveRepository.getFetchedConditions(diveIds)).length;

  /// When each of [diveIds] that [countFetched] counts was entered: the time
  /// its weather is fetched for. Read it on either side of a change that may
  /// move a dive.
  Future<Map<String, DateTime>> fetchedTimes(Set<String> diveIds) async => {
    for (final f in await _diveRepository.getFetchedConditions(diveIds))
      f.candidate.id: f.candidate.dateTime,
  };

  /// The weather of [diveIds] as stored now, for [restoreConditions].
  Future<Map<String, StoredConditions>> storedConditions(Set<String> diveIds) =>
      _diveRepository.getStoredConditions(diveIds);

  /// Takes a [refetch] back: [before] and [after] are [storedConditions] on
  /// either side of it.
  Future<void> restoreConditions({
    required Map<String, StoredConditions> before,
    required Map<String, StoredConditions> after,
  }) async {
    await _diveRepository.restoreConditions(before: before, after: after);
    refreshAfterWeatherWrite(before.keys.toSet());
  }

  /// Fetches the weather again for the dives of [diveIds] whose weather came
  /// from a fetch, and replaces it: for dives whose time was corrected, which
  /// hold the weather of the time they had before (issue #6272). Ask the
  /// diver first.
  ///
  /// A dive keeps its weather when the archive has nothing for the new time
  /// or cannot be reached. Air temperature and surface pressure are kept as
  /// well, as [DiveRepository.replaceDiveConditions] says. The result names
  /// the dives worth another run, those whose request failed and after a
  /// cancel those not come to: [refetch] can be called again with them.
  ///
  /// With [operationId], the change-log operation that moved the dives, each
  /// write is filed under it as in [run], so that reverting the move takes
  /// its weather back too.
  Future<BulkConditionsResult> refetch({
    required Set<String> diveIds,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
    String? operationId,
  }) async {
    final fetched = await _diveRepository.getFetchedConditions(diveIds);
    final weatherOf = {for (final f in fetched) f.candidate.id: f.weather};
    final written = <String>{};
    var unavailable = 0;
    var unreached = 0;
    var changedMeanwhile = 0;
    final retryIds = weatherOf.keys.toSet();
    void report() => onProgress?.call(
      BulkConditionsProgress(
        completed: written.length + unavailable + unreached + changedMeanwhile,
        total: fetched.length,
      ),
    );
    final cancelled = await _fetchEach(
      [for (final f in fetched) f.candidate],
      isCancelled: isCancelled,
      requestTimeout: requestTimeout,
      onUnreached: (_) {
        unreached++;
        report();
      },
      onEach: (candidate, weather) async {
        retryIds.remove(candidate.id);
        if (weather == null || !weather.hasReplacingValues) {
          unavailable++;
        } else {
          Future<bool> write() => _diveRepository.replaceDiveConditions(
            candidate.id,
            fetchedFor: (
              siteId: candidate.siteId,
              entryTime: candidate.dateTime,
            ),
            place: (
              latitude: candidate.latitude,
              longitude: candidate.longitude,
            ),
            replacing: weatherOf[candidate.id]!,
            keepOwnDescription: true,
            windSpeed: weather.windSpeed,
            windDirection: weather.windDirection,
            cloudCover: weather.cloudCover,
            precipitation: weather.precipitation,
            humidity: weather.humidity,
            weatherCode: weather.weatherCode,
            airTemp: weather.airTemp,
            surfacePressure: weather.surfacePressure,
            source: WeatherSource.openMeteo,
            fetchedAt: DateTime.now(),
          );
          if (await _fileUnder(operationId, write)) {
            written.add(candidate.id);
          } else {
            changedMeanwhile++;
          }
        }
        report();
      },
    ).whenComplete(() => refreshAfterWeatherWrite(written));
    return BulkConditionsResult(
      filled: written.length,
      unavailable: unavailable,
      unreached: unreached,
      unchanged: 0,
      changedMeanwhile: changedMeanwhile,
      total: fetched.length,
      cancelled: cancelled,
      retryIds: retryIds,
    );
  }

  /// Runs [write] as part of [operationId], or as the diver's own without
  /// one. In one transaction, since the triggers' context is the whole
  /// database's: a save of the diver's that slipped in would be filed, and
  /// undone, with that operation.
  static Future<bool> _fileUnder(
    String? operationId,
    Future<bool> Function() write,
  ) {
    if (operationId == null) return write();
    final db = DatabaseService.instance.database;
    return SyncEventBus.holdNotices(
      () => db.transaction(
        () => ChangeLogScope.run(
          db,
          source: ChangeLogSource.automatic,
          reopenId: operationId,
          body: write,
        ),
      ),
    );
  }

  /// How many requests in a row may stall or fail before an unwatched [run]
  /// gives up.
  static const _maxFailuresInARow = 2;

  /// Logged dives among [diveIds] that a fetch has a location for, newest
  /// first: only those with an empty weather column when [missingOnly], as
  /// [run] fetches for, or every one of them, for a fetch that replaces
  /// weather already there. Does not contact the network.
  Future<List<ConditionsCandidate>> candidates({
    String? diverId,
    Set<String>? diveIds,
    bool missingOnly = true,
  }) => _diveRepository.getConditionsCandidates(
    diverId: diverId,
    diveIds: diveIds,
    missingOnly: missingOnly,
  );

  /// Fetches the archive's weather for each of [candidates] in order, and
  /// hands it to [onEach] with the dive, null when the archive had nothing
  /// for its place and day. Writes nothing itself: [run] fills the dives,
  /// and an agent's fetch turns the weather into a plan the diver allows.
  ///
  /// [isCancelled] is polled before each dive. With [requestTimeout], an
  /// archive request still unanswered after it is cancelled, so one stalled
  /// connection cannot hold the whole run or stay open behind it: the dives
  /// at that place and day are not handed on at all, which tells a stall
  /// (worth asking again) from a day the archive has nothing for.
  ///
  /// With [onUnreached], the dives of a stalled request are handed to it, and
  /// so are those of one that failed, which [onEach] otherwise gets as null.
  /// Returns whether the run was cancelled before every dive was reached.
  Future<bool> fetchEach(
    List<ConditionsCandidate> candidates, {
    required Future<void> Function(
      ConditionsCandidate candidate,
      WeatherData? weather,
    )
    onEach,
    void Function(ConditionsCandidate candidate)? onUnreached,
    bool Function()? isCancelled,
    Duration? requestTimeout,
  }) => _fetchEach(
    candidates,
    onEach: onEach,
    onUnreached: onUnreached,
    isCancelled: isCancelled,
    requestTimeout: requestTimeout,
  );

  /// [fetchEach], also ending as cancelled after [maxFailuresInARow] requests
  /// in a row have stalled or failed. Given it, the dives of a failed request
  /// are not handed to [onEach] either, as those of a stalled one never are.
  /// [recheck] gives the dive as it is now, right before its request, or null
  /// to pass over it.
  Future<bool> _fetchEach(
    List<ConditionsCandidate> candidates, {
    required Future<void> Function(
      ConditionsCandidate candidate,
      WeatherData? weather,
    )
    onEach,
    void Function(ConditionsCandidate candidate)? onUnreached,
    bool Function()? isCancelled,
    Duration? requestTimeout,
    int? maxFailuresInARow,
    Future<ConditionsCandidate?> Function(ConditionsCandidate)? recheck,
  }) async {
    final tellsFailures = onUnreached != null || maxFailuresInARow != null;
    var failuresInARow = 0;
    // One archive response can serve every dive made at the same place on the
    // same day, which on a two-tank morning or a liveaboard is most of them.
    // The raw hourly block is cached, not a mapped result, so each dive still
    // reads the sample for its own entry hour.
    final cache = <_FetchKey, Map<String, dynamic>?>{};
    // Places and days whose request stalled, or failed for a caller that
    // wants to know: not cached as "nothing", so a later call asks again, and
    // not asked twice here, so each costs one timeout however many dives
    // share it.
    final unanswered = <_FetchKey>{};

    for (final listed in candidates) {
      if (isCancelled?.call() ?? false) return true;
      final candidate = recheck == null ? listed : await recheck(listed);
      if (candidate == null) continue;

      final key = _keyFor(candidate);
      if (unanswered.contains(key)) {
        onUnreached?.call(candidate);
        continue;
      }
      final Map<String, dynamic>? hourly;
      if (cache.containsKey(key)) {
        hourly = cache[key];
      } else {
        var timedOut = false;
        var failed = false;
        // Completed on a timeout so the stalled request is cancelled, not
        // left holding a connection while the run moves on.
        final abort = requestTimeout == null ? null : Completer<void>();
        final request = _fetch(
          candidate,
          abortTrigger: abort?.future,
          onFailed: () => failed = true,
        );
        final answer = await (requestTimeout == null
            ? request
            : request.timeout(
                requestTimeout,
                onTimeout: () {
                  timedOut = true;
                  abort!.complete();
                  return null;
                },
              ));
        // The pacing exists to space out the NEXT request. A run cancelled
        // while this one was in flight has no next request, so waiting would
        // only make the button feel unresponsive.
        if (requestDelay > Duration.zero && !(isCancelled?.call() ?? false)) {
          await Future<void>.delayed(requestDelay);
        }
        if (timedOut || (failed && tellsFailures)) {
          unanswered.add(key);
          onUnreached?.call(candidate);
          if (++failuresInARow == maxFailuresInARow) return true;
          continue;
        }
        failuresInARow = 0;
        cache[key] = answer;
        hourly = answer;
      }

      // Dive times are a wall clock flagged UTC. The request asked for the
      // site's own timezone and the mapper matches on wall-clock fields, so
      // the stored value is handed on as is.
      final weather = hourly == null
          ? null
          : _weatherService.mapHourly(hourly, entryTime: candidate.dateTime);
      await onEach(candidate, weather);
    }
    return false;
  }

  _FetchKey _keyFor(ConditionsCandidate candidate) => (
    date:
        '${candidate.dateTime.year}-'
        '${candidate.dateTime.month}-${candidate.dateTime.day}',
    latitude: candidate.latitude.toStringAsFixed(5),
    longitude: candidate.longitude.toStringAsFixed(5),
  );

  /// One place-and-day fetch. A failure here is per-day, not per-run:
  /// [WeatherService] already degrades every network and parse failure to
  /// null and logs it, so the archive being unhelpful about one place and date
  /// is reported as unavailable, or through [onFailed] as worth another try,
  /// rather than stranding the rest of the logbook.
  /// No second catch here: it would be unreachable, and swallowing a genuinely
  /// unexpected error would only hide it.
  Future<Map<String, dynamic>?> _fetch(
    ConditionsCandidate candidate, {
    Future<void>? abortTrigger,
    void Function()? onFailed,
  }) {
    final wallClock = candidate.dateTime;
    return _weatherService.fetchHourly(
      latitude: candidate.latitude,
      longitude: candidate.longitude,
      date: DateTime(wallClock.year, wallClock.month, wallClock.day),
      abortTrigger: abortTrigger,
      onFailed: onFailed,
    );
  }
}
