import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/safety/presentation/providers/no_fly_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_phone_state.dart';

/// Builds what the phone tells the watch about one diver (issue #637).
///
/// The diver is the one the watch is bound to, who need not be the active
/// one, so settings are read for that diver through [settingsFor] and never
/// from the active diver's provider.
class WatchStateBuilder {
  WatchStateBuilder({
    required DiveRepository dives,
    required Future<AppSettings> Function(String diverId) settingsFor,
    required Future<String?> Function(String diverId) diverName,
  }) : _dives = dives,
       _settingsFor = settingsFor,
       _diverName = diverName;

  final DiveRepository _dives;
  final Future<AppSettings> Function(String diverId) _settingsFor;
  final Future<String?> Function(String diverId) _diverName;

  /// The state of [diverId] at [now], a true instant.
  ///
  /// Stored dive times are clock digits, with no word on whose clock. The
  /// end of the last dive and the entry of an open one are read as the
  /// no-fly time reads them ([recentNoFlyDives]): on the clock of the place
  /// the dive took place, not only the phone's now. So the watch's surface
  /// interval is the Lock Screen's, it starts where its own no-fly time
  /// counts from, and it compares with the true instants of the watch's own
  /// marks, wherever the phone has travelled since.
  Future<WatchPhoneState> build({
    required String diverId,
    required DateTime now,
    required String sitesHash,
  }) async {
    final settings = await _settingsFor(diverId);
    final instant = now.toUtc();
    final recent = await recentNoFlyDives(
      _dives,
      diverId: diverId,
      now: instant,
    );

    // An open draft ends "now" for no-fly, so every one is among these.
    final inWaterSince = _latest([
      for (final dive in recent) dive.inWaterSince,
    ]);
    DateTime? lastSurfacedAt;
    if (inWaterSince == null) {
      // The dives the Lock Screen counts from ([NoFlyService.isRecent]),
      // one dated a little ahead by its computer's clock included.
      lastSurfacedAt =
          _latest([
            for (final dive in recent)
              if (NoFlyService.isRecent(dive.endTime, now: instant))
                dive.endTime,
          ]) ??
          await _lastSurfacedBefore(diverId, instant);
    }

    final noFly = const NoFlyService().evaluate(
      dives: recent,
      preset: settings.noFlyPreset,
      now: instant,
    );

    return WatchPhoneState(
      enabled: true,
      diverName: await _diverName(diverId) ?? '',
      diverId: diverId,
      computedAt: now,
      inWaterSince: inWaterSince,
      lastSurfacedAt: lastSurfacedAt,
      noFlyUntil: noFly?.until,
      noFlyCategory: noFly?.category,
      noFlyPreset: settings.noFlyPreset,
      distanceUnit: settings.distanceUnit,
      timeFormat: settings.timeFormat,
      sitesHash: sitesHash,
    );
  }

  /// The end of the last dive when it is older than the no-fly window, so
  /// none of [recentNoFlyDives] is it. Nothing counts down from a dive that
  /// old; the watch still needs it to close a dive of its own that the
  /// phone ended long ago. Read on the phone's clock: its place is not
  /// loaded here, and a few hours either way change nothing that far back.
  Future<DateTime?> _lastSurfacedBefore(String diverId, DateTime now) async {
    final last = await _dives.getMostRecentDiveTimes(
      diverId: diverId,
      notAfter: asWallClockUtc(now.toLocal()),
    );
    return last?.effectiveExitInstant;
  }

  static DateTime? _latest(Iterable<DateTime?> times) => times.nonNulls.fold(
    null,
    (latest, time) => latest == null || time.isAfter(latest) ? time : latest,
  );
}
