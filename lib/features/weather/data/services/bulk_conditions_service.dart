import 'dart:async';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';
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

  /// How long [run] waits for one request before its dives count as
  /// unavailable. Its dialog stays until the run has stopped, so a connection
  /// that went dead must not hold it.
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
  /// written and reports `cancelled: true`.
  ///
  /// A dive whose place or entry time changed while its weather was fetched
  /// is left alone, also when its site only got other coordinates: the
  /// weather is not that of its new place.
  Future<BulkConditionsResult> run({
    String? diverId,
    Set<String>? diveIds,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final candidates = await _diveRepository.getDivesNeedingConditions(
      diverId: diverId,
      diveIds: diveIds,
    );

    var filled = 0;
    var unavailable = 0;
    var unchanged = 0;

    final cancelled = await fetchEach(
      candidates,
      isCancelled: isCancelled,
      requestTimeout: requestTimeout,
      onEach: (candidate, weather) async {
        if (weather == null) {
          unavailable++;
        } else {
          final wrote = await _diveRepository.fillDiveConditions(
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
          if (wrote) {
            filled++;
          } else {
            unchanged++;
          }
        }

        onProgress?.call(
          BulkConditionsProgress(
            completed: filled + unavailable + unchanged,
            total: candidates.length,
          ),
        );
      },
    );

    // Dives of a stalled request are not handed on.
    if (!cancelled) unavailable = candidates.length - filled - unchanged;
    return BulkConditionsResult(
      filled: filled,
      unavailable: unavailable,
      unchanged: unchanged,
      total: candidates.length,
      cancelled: cancelled,
    );
  }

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
  /// connection cannot hold the whole run or stay open behind it: the dives at that place and day
  /// are not handed on at all, which tells a stall (worth asking again) from
  /// a day the archive has nothing for.
  ///
  /// With [onUnreached], the dives of a stalled request are handed to it, and
  /// so are those of one that failed, which [onEach] otherwise gets as null.
  /// Returns whether the run was cancelled
  /// before every dive was reached.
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
  }) async {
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

    for (final candidate in candidates) {
      if (isCancelled?.call() ?? false) return true;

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
        if (timedOut || (failed && onUnreached != null)) {
          unanswered.add(key);
          onUnreached?.call(candidate);
          continue;
        }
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
