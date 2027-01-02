import 'package:flutter/services.dart';
import 'package:health/health.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_import/domain/entities/health_sample.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/dive_import/domain/entities/imported_dive.dart';
import 'package:submersion/features/dive_import/domain/services/health_import_service.dart';
import 'package:submersion/features/dive_import/domain/services/health_source.dart';

/// Answers "can this device do HealthKit at all", or null when unknowable.
typedef HealthDataAvailabilityProbe = Future<bool?> Function();

/// HealthKit implementation of HealthImportService for Apple platforms.
///
/// Fetches underwater diving workouts and associated data (depth, temperature,
/// heart rate) from Apple HealthKit. Only available on iOS.
class HealthKitService implements HealthImportService {
  HealthKitService({
    Health? health,
    bool? isPlatformSupported,
    HealthDataAvailabilityProbe? healthDataAvailable,
    HealthSourceIdResolver? ownHealthSourceId,
  }) : _health = health ?? Health(),
       _isPlatformSupported = isPlatformSupported ?? HostPlatform.isIOS,
       _healthDataAvailableProbe = healthDataAvailable ?? _askPlatform,
       _ownHealthSourceIdResolver = ownHealthSourceId ?? _runningBundleId;

  final Health _health;
  final bool _isPlatformSupported;
  final HealthDataAvailabilityProbe _healthDataAvailableProbe;
  final HealthSourceIdResolver _ownHealthSourceIdResolver;

  /// How long to wait for the running app's bundle identifier.
  static const _bundleIdLookupTimeout = Duration(seconds: 2);

  /// The running app's bundle identifier, which on iOS is the source
  /// HealthKit records for what this app saves.
  static Future<String> _runningBundleId() async =>
      (await PackageInfo.fromPlatform()).packageName;

  /// The source of the records this app saved to Health, resolved once per
  /// service. Falls back to [releaseHealthSourceId] when the lookup fails,
  /// times out or answers with nothing.
  Future<String> get _ownHealthSourceId =>
      _ownHealthSourceIdCache ??= _resolveOwnHealthSourceId();

  Future<String>? _ownHealthSourceIdCache;

  /// Never throws, so the memoised future can never be a poisoned one.
  Future<String> _resolveOwnHealthSourceId() async {
    try {
      final id = await _ownHealthSourceIdResolver().timeout(
        _bundleIdLookupTimeout,
      );
      return id.isEmpty ? releaseHealthSourceId : id;
    } catch (_) {
      return releaseHealthSourceId;
    }
  }

  /// The health plugin's own method channel.
  static const MethodChannel _pluginChannel = MethodChannel('flutter_health');

  /// Ask the platform whether HealthKit exists on this device.
  ///
  /// `Platform.isIOS` is not a capability check: it says yes on hardware with
  /// no Health app at all (iPadOS before 17). `HKHealthStore
  /// .isHealthDataAvailable()` is the honest answer, and the plugin's native
  /// side already serves it under `checkIfHealthDataAvailable` — its Dart API
  /// simply never calls it, so we go to the channel directly.
  ///
  /// Returns null when the answer cannot be obtained (channel missing, no
  /// binding in a unit test, plugin renamed the handler). Null is "unknown",
  /// never a refusal.
  static Future<bool?> _askPlatform() async {
    try {
      return await _pluginChannel.invokeMethod<bool>(
        'checkIfHealthDataAvailable',
      );
    } catch (_) {
      return null;
    }
  }

  /// True unless the platform states outright that HealthKit is unavailable.
  ///
  /// Asked once per service. Whether the hardware has HealthKit cannot change
  /// while the app runs, and every entry point below needs the answer, so the
  /// in-flight future is shared rather than re-queried four times a wizard.
  Future<bool> get _healthKitExists =>
      _healthKitExistsCache ??= _resolveHealthKitExists();

  Future<bool>? _healthKitExistsCache;

  /// Never throws, so the memoised future can never be a poisoned one.
  Future<bool> _resolveHealthKitExists() async {
    try {
      return await _healthDataAvailableProbe() ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Everything we ask HealthKit for read access to.
  ///
  /// [HealthDataType.UNDERWATER_DEPTH] and [HealthDataType.WATER_TEMPERATURE]
  /// are the dive-specific series an Apple Watch Ultra records; without them
  /// an imported dive has no profile and a max depth of zero.
  ///
  /// [HealthDataType.ACTIVE_ENERGY_BURNED] is for the workout's own energy
  /// total: Health may hold that back from an app not allowed to read energy,
  /// and says nothing when it does.
  ///
  /// Safe to request wholesale below iOS 16, where the plugin never registers
  /// those two. Its `requestAuthorization` logs an unknown type and moves on,
  /// leaving it out of the read set, then authorises the types it did resolve.
  /// An older device is granted workouts and heart rate as usual.
  static const List<HealthDataType> _readTypes = [
    HealthDataType.WORKOUT,
    HealthDataType.HEART_RATE,
    HealthDataType.UNDERWATER_DEPTH,
    HealthDataType.WATER_TEMPERATURE,
    HealthDataType.ACTIVE_ENERGY_BURNED,
  ];

  /// Read for heart rate, recovery and sleep on dives (issue #637).
  static const List<HealthDataType> _metricsTypes = [
    HealthDataType.HEART_RATE,
    HealthDataType.HEART_RATE_VARIABILITY_SDNN,
    ..._sleepTypes,
  ];

  static const List<HealthDataType> _bodyCompositionTypes = [
    HealthDataType.WEIGHT,
    HealthDataType.BODY_FAT_PERCENTAGE,
    HealthDataType.HEIGHT,
    HealthDataType.LEAN_BODY_MASS,
  ];

  /// Asleep, however it was logged: since watchOS 9 the watch writes the
  /// stages (core, deep, REM) and leaves "asleep" to older watches and other
  /// apps. All four read under the one sleep permission.
  static const List<HealthDataType> _sleepTypes = [
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.SLEEP_LIGHT,
    HealthDataType.SLEEP_DEEP,
    HealthDataType.SLEEP_REM,
  ];

  /// Types used to probe permission state.
  ///
  /// Deliberately narrower than [_readTypes]. Where `requestAuthorization`
  /// shrugs an unknown type off, `hasPermissions` short-circuits the whole
  /// probe to false on one, so probing with the iOS 16+ dive types would make
  /// every pre-iOS-16 device look permanently denied.
  static const List<HealthDataType> _probeTypes = [
    HealthDataType.WORKOUT,
    HealthDataType.HEART_RATE,
  ];

  /// Widest gap between a depth sample and an auxiliary (temperature or heart
  /// rate) sample for the two to be considered contemporaneous.
  static const Duration _auxiliaryMatchWindow = Duration(seconds: 30);

  @override
  ImportSource get source => ImportSource.appleWatch;

  @override
  Future<bool> isAvailable() async =>
      _isPlatformSupported && await _healthKitExists;

  @override
  Future<HealthPermissionStatus> permissionStatus() async {
    if (!_isPlatformSupported || !await _healthKitExists) {
      return HealthPermissionStatus.unsupported;
    }

    try {
      final granted = await _health.hasPermissions(
        _probeTypes,
        permissions: _probeTypes.map((_) => HealthDataAccess.READ).toList(),
      );
      if (granted == null) {
        // iOS never discloses read access. Not an answer, not a denial.
        return HealthPermissionStatus.undetermined;
      }
      return granted
          ? HealthPermissionStatus.granted
          : HealthPermissionStatus.denied;
    } catch (_) {
      // A failed probe is not a denial. Reporting "unsupported" here would
      // block the read, which is the exact mistake that broke this import.
      return HealthPermissionStatus.undetermined;
    }
  }

  @override
  Future<bool> hasPermissions() async =>
      await permissionStatus() == HealthPermissionStatus.granted;

  @override
  Future<bool> requestMetricsPermissions() async {
    if (!_isPlatformSupported || !await _healthKitExists) {
      return false;
    }
    try {
      await _health.configure();
      return await _health.requestAuthorization(
        _metricsTypes,
        permissions: _metricsTypes.map((_) => HealthDataAccess.READ).toList(),
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestBodyCompositionPermissions() async {
    if (!_isPlatformSupported || !await _healthKitExists) return false;
    try {
      await _health.configure();
      return await _health.requestAuthorization(
        _bodyCompositionTypes,
        permissions: _bodyCompositionTypes
            .map((_) => HealthDataAccess.READ)
            .toList(),
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermissions() async {
    if (!_isPlatformSupported || !await _healthKitExists) {
      return false;
    }

    try {
      // Configure the health plugin
      await _health.configure();

      // Request authorization for read types
      final authorized = await _health.requestAuthorization(
        _readTypes,
        permissions: _readTypes.map((_) => HealthDataAccess.READ).toList(),
      );

      return authorized;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<ImportedDive>> fetchDives({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    // Only a definitive "no" stops us. An undetermined status is the normal
    // answer for a granted read on iOS, so querying is the only way to find
    // out what is actually there.
    final status = await permissionStatus();
    if (!status.canAttemptRead) {
      return [];
    }

    // Fetch workouts in the date range
    final workouts = await _fetchType(
      HealthDataType.WORKOUT,
      startDate,
      endDate,
    );

    // Filter for underwater diving workouts only
    final diveWorkouts = workouts.where((data) {
      if (data.value is! WorkoutHealthValue) return false;
      final workout = data.value as WorkoutHealthValue;
      return workout.workoutActivityType ==
          HealthWorkoutActivityType.UNDERWATER_DIVING;
    }).toList();

    // Convert each workout to an ImportedDive
    final dives = <ImportedDive>[];
    for (final workout in diveWorkouts) {
      final dive = await _workoutToDive(workout);
      if (dive != null) {
        dives.add(dive);
      }
    }

    // Sort by start time descending (newest first)
    dives.sort((a, b) => b.startTime.compareTo(a.startTime));

    return dives;
  }

  @override
  Future<List<ImportedProfileSample>> fetchDiveProfile(String sourceId) async {
    // Profile data is already fetched as part of the dive
    // This method exists for lazy loading if needed in the future
    return [];
  }

  @override
  Future<List<HealthSample>> fetchHeartRate({
    required DateTime start,
    required DateTime end,
  }) => _samples(HealthDataType.HEART_RATE, start, end);

  @override
  Future<List<HealthSample>> fetchHrv({
    required DateTime start,
    required DateTime end,
  }) => _samples(HealthDataType.HEART_RATE_VARIABILITY_SDNN, start, end);

  @override
  Future<List<SleepInterval>> fetchSleep({
    required DateTime start,
    required DateTime end,
  }) async {
    // One type at a time, so a type this device cannot read costs only its
    // own samples. Overlaps (a phone and a watch both logging) are joined
    // by the calculator.
    return [
      for (final type in _sleepTypes)
        for (final p in await _fetchType(type, start, end))
          SleepInterval(start: p.dateFrom.toUtc(), end: p.dateTo.toUtc()),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  @override
  Future<List<HealthBodyMeasurement>> fetchBodyMeasurements({
    required DateTime start,
    required DateTime end,
  }) async {
    if (!_isPlatformSupported || !await _healthKitExists) return const [];
    final result = <HealthBodyMeasurement>[];
    for (final type in _bodyCompositionTypes) {
      for (final point in await _fetchType(type, start, end)) {
        final measurement = _normalizeBodyMeasurement(type, point);
        if (measurement == null) continue;
        result.add(
          HealthBodyMeasurement(
            id: '${measurement.type.name}:${point.uuid}',
            type: measurement.type,
            value: measurement.value,
            canonicalUnit: measurement.unit,
            sourceUnit: point.unit.name,
            measuredAt: point.dateFrom.toUtc(),
            endedAt: point.dateTo.toUtc(),
            sourceId: point.sourceId,
            sourceName: point.sourceName,
            sourceDeviceId: point.sourceDeviceId,
            deviceModel: point.deviceModel,
          ),
        );
      }
    }
    result.sort((a, b) {
      final at = a.measuredAt.compareTo(b.measuredAt);
      return at != 0 ? at : a.id.compareTo(b.id);
    });
    return result;
  }

  Future<List<HealthSample>> _samples(
    HealthDataType type,
    DateTime start,
    DateTime end,
  ) async => [
    for (final v in _numericSeries(await _fetchType(type, start, end)))
      HealthSample(at: v.time.toUtc(), value: v.value),
  ];

  /// Read one data type, isolating its failures.
  ///
  /// The plugin queries types in a loop and rethrows, so batching types means
  /// one unsupported type (the dive series below iOS 16) or one revoked type
  /// discards every other type's samples too.
  ///
  /// What this app saved to Health itself is left out: an exported dive's
  /// workout would otherwise import as a new Apple Watch dive, and its depth
  /// and heart rate would merge into a watch dive at the same time.
  Future<List<HealthDataPoint>> _fetchType(
    HealthDataType type,
    DateTime startTime,
    DateTime endTime,
  ) async {
    try {
      final points = await _health.getHealthDataFromTypes(
        types: [type],
        startTime: startTime,
        endTime: endTime,
      );
      final ownSource = await _ownHealthSourceId;
      return [
        for (final point in points)
          if (point.sourceId != ownSource) point,
      ];
    } catch (_) {
      return [];
    }
  }

  ({HealthBodyMeasurementType type, double value, String unit})?
  _normalizeBodyMeasurement(HealthDataType type, HealthDataPoint point) {
    if (point.value is! NumericHealthValue) return null;
    final raw = (point.value as NumericHealthValue).numericValue.toDouble();
    return switch (type) {
      HealthDataType.WEIGHT => (
        type: HealthBodyMeasurementType.bodyMass,
        value: _massKg(raw, point.unit),
        unit: 'kg',
      ),
      HealthDataType.BODY_FAT_PERCENTAGE => (
        type: HealthBodyMeasurementType.bodyFatPercentage,
        value: _percentage(raw, point.unit),
        unit: 'percent',
      ),
      HealthDataType.HEIGHT => (
        type: HealthBodyMeasurementType.height,
        value: _heightCm(raw, point.unit),
        unit: 'cm',
      ),
      HealthDataType.LEAN_BODY_MASS => (
        type: HealthBodyMeasurementType.leanBodyMass,
        value: _massKg(raw, point.unit),
        unit: 'kg',
      ),
      _ => null,
    };
  }

  double _massKg(double value, HealthDataUnit unit) => switch (unit) {
    HealthDataUnit.GRAM => value / 1000,
    HealthDataUnit.OUNCE => value * 0.028349523125,
    HealthDataUnit.POUND => value * 0.45359237,
    HealthDataUnit.STONE => value * 6.35029318,
    _ => value,
  };

  double _heightCm(double value, HealthDataUnit unit) => switch (unit) {
    HealthDataUnit.METER => value * 100,
    HealthDataUnit.INCH => value * 2.54,
    HealthDataUnit.FOOT => value * 30.48,
    _ => value,
  };

  double _percentage(double value, HealthDataUnit unit) =>
      unit == HealthDataUnit.PERCENT && value <= 1 ? value * 100 : value;

  /// Convert a HealthKit workout to an ImportedDive entity.
  Future<ImportedDive?> _workoutToDive(HealthDataPoint workoutPoint) async {
    if (workoutPoint.value is! WorkoutHealthValue) return null;

    final workout = workoutPoint.value as WorkoutHealthValue;
    final startTime = workoutPoint.dateFrom;
    final endTime = workoutPoint.dateTo;

    // Fetch associated samples for this workout time range
    final samples = await _fetchWorkoutSamples(startTime, endTime);

    // Calculate summary statistics
    final maxDepth = _calculateMaxDepth(samples);
    final avgDepth = _calculateAvgDepth(samples);
    final tempRange = _calculateTemperatureRange(samples);
    final avgHeartRate = _calculateAvgHeartRate(samples);

    // HealthKit reports real instants, which the sample queries and offsets
    // above need. Dives are stored as the wall clock the diver saw, flagged
    // UTC, as every other importer produces them; handing on the instant
    // shifted an Apple Watch dive by the device's UTC offset in the log, in
    // duplicate matching and in checklist linking (issue #2810). The end keeps
    // the real duration, so a DST change mid-dive cannot stretch it.
    final wallClockStart = asWallClockUtc(startTime.toLocal());

    return ImportedDive(
      sourceId: workoutPoint.uuid,
      source: ImportSource.appleWatch,
      startTime: wallClockStart,
      startInstant: startTime.toUtc(),
      endTime: wallClockStart.add(endTime.difference(startTime)),
      maxDepth: maxDepth,
      avgDepth: avgDepth > 0 ? avgDepth : null,
      minTemperature: tempRange.min,
      maxTemperature: tempRange.max,
      avgHeartRate: avgHeartRate,
      activeEnergyKcal: _activeEnergyKcal(workout),
      profile: samples,
      sourceFileName: null,
      sourceFileFormat: 'healthkit',
    );
  }

  /// Despite its name, HealthKit's `totalEnergyBurned` is active energy:
  /// HKWorkout.h defines it as "the total active energy burned during the
  /// course of the workout".
  double? _activeEnergyKcal(WorkoutHealthValue workout) {
    final value = workout.totalEnergyBurned?.toDouble();
    if (value == null || value <= 0) return null;
    return switch (workout.totalEnergyBurnedUnit) {
      HealthDataUnit.KILOCALORIE ||
      HealthDataUnit.LARGE_CALORIE ||
      null => value,
      HealthDataUnit.JOULE => value / 4184,
      _ => null,
    };
  }

  /// Build the dive profile from the depth, temperature, and heart rate
  /// series HealthKit recorded across the workout's time range.
  ///
  /// Depth drives the timeline — it is the one series that defines a dive
  /// profile. Temperature and heart rate are sampled far less often, so each
  /// depth point picks up the nearest reading within
  /// [_auxiliaryMatchWindow]. When no depth series exists (an older watch, or
  /// depth access declined) the heart rate series is used on its own so the
  /// dive still imports.
  Future<List<ImportedProfileSample>> _fetchWorkoutSamples(
    DateTime startTime,
    DateTime endTime,
  ) async {
    final depthPoints = _numericSeries(
      await _fetchType(HealthDataType.UNDERWATER_DEPTH, startTime, endTime),
    );
    final temperaturePoints = _numericSeries(
      await _fetchType(HealthDataType.WATER_TEMPERATURE, startTime, endTime),
    );
    final heartRatePoints = _numericSeries(
      await _fetchType(HealthDataType.HEART_RATE, startTime, endTime),
    );

    if (depthPoints.isEmpty) {
      return _heartRateOnlyProfile(startTime, heartRatePoints);
    }

    // Collapse to one entry per second, keeping the deepest reading. HealthKit
    // can hold several samples for the same instant across sources.
    final deepestBySecond = <int, double>{};
    for (final point in depthPoints) {
      final second = point.time.difference(startTime).inSeconds;
      if (second < 0) continue;
      final existing = deepestBySecond[second];
      if (existing == null || point.value > existing) {
        deepestBySecond[second] = point.value;
      }
    }

    final seconds = deepestBySecond.keys.toList()..sort();

    return [
      for (final second in seconds)
        ImportedProfileSample(
          timeSeconds: second,
          depth: deepestBySecond[second]!,
          temperature: _nearestValue(
            temperaturePoints,
            startTime.add(Duration(seconds: second)),
          ),
          heartRate: _nearestValue(
            heartRatePoints,
            startTime.add(Duration(seconds: second)),
          )?.round(),
        ),
    ];
  }

  /// Fallback profile for dives with no depth series: heart rate at depth 0.
  List<ImportedProfileSample> _heartRateOnlyProfile(
    DateTime startTime,
    List<_TimedValue> heartRatePoints,
  ) {
    return [
      for (final point in heartRatePoints)
        if (!point.time.isBefore(startTime))
          ImportedProfileSample(
            timeSeconds: point.time.difference(startTime).inSeconds,
            depth: 0.0,
            heartRate: point.value.round(),
          ),
    ];
  }

  /// Reduce raw data points to a time-sorted numeric series.
  List<_TimedValue> _numericSeries(List<HealthDataPoint> points) {
    final series = <_TimedValue>[
      for (final point in points)
        if (point.value is NumericHealthValue)
          _TimedValue(
            point.dateFrom,
            (point.value as NumericHealthValue).numericValue.toDouble(),
          ),
    ];
    series.sort((a, b) => a.time.compareTo(b.time));
    return series;
  }

  /// Value of the series entry closest to [at], or null when the series is
  /// empty or its closest entry is further away than [_auxiliaryMatchWindow].
  ///
  /// [series] must be sorted by time; a binary search keeps merging a
  /// thousand-sample depth series against the other series linear rather than
  /// quadratic.
  double? _nearestValue(List<_TimedValue> series, DateTime at) {
    if (series.isEmpty) return null;

    var low = 0;
    var high = series.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (series[mid].time.isBefore(at)) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }

    // `low` is the first entry at or after `at`; its predecessor is the last
    // entry before it. The nearest entry is one of those two.
    _TimedValue? best;
    var bestGap = _auxiliaryMatchWindow + const Duration(microseconds: 1);
    for (final index in [low - 1, low]) {
      if (index < 0 || index >= series.length) continue;
      final gap = series[index].time.difference(at).abs();
      if (gap < bestGap) {
        best = series[index];
        bestGap = gap;
      }
    }

    return best?.value;
  }

  /// Calculate maximum depth from samples.
  double _calculateMaxDepth(List<ImportedProfileSample> samples) {
    if (samples.isEmpty) return 0.0;
    return samples.map((s) => s.depth).reduce((a, b) => a > b ? a : b);
  }

  /// Calculate average depth from samples, weighted by elapsed time.
  double _calculateAvgDepth(List<ImportedProfileSample> samples) {
    return timeWeightedMean(
          samples,
          time: (s) => s.timeSeconds,
          value: (s) => s.depth,
        ) ??
        0.0;
  }

  /// Calculate temperature range from samples.
  ({double? min, double? max}) _calculateTemperatureRange(
    List<ImportedProfileSample> samples,
  ) {
    final temps = samples
        .map((s) => s.temperature)
        .whereType<double>()
        .toList();
    if (temps.isEmpty) return (min: null, max: null);

    return (
      min: temps.reduce((a, b) => a < b ? a : b),
      max: temps.reduce((a, b) => a > b ? a : b),
    );
  }

  /// Calculate average heart rate from samples.
  double? _calculateAvgHeartRate(List<ImportedProfileSample> samples) {
    final hrs = samples.map((s) => s.heartRate).whereType<int>().toList();
    if (hrs.isEmpty) return null;

    final sum = hrs.reduce((a, b) => a + b);
    return sum / hrs.length;
  }
}

/// A single numeric reading at a point in time.
class _TimedValue {
  const _TimedValue(this.time, this.value);

  final DateTime time;
  final double value;
}
