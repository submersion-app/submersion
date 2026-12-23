import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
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
    required DiveDraftRepository drafts,
    required Future<AppSettings> Function(String diverId) settingsFor,
    required Future<String?> Function(String diverId) diverName,
  }) : _dives = dives,
       _drafts = drafts,
       _settingsFor = settingsFor,
       _diverName = diverName;

  final DiveRepository _dives;
  final DiveDraftRepository _drafts;
  final Future<AppSettings> Function(String diverId) _settingsFor;
  final Future<String?> Function(String diverId) _diverName;

  /// The state of [diverId] at [now], a true instant. Stored dive times
  /// are clock digits flagged UTC; each is read in the device's zone before
  /// it is sent, and before any interval is added to it.
  Future<WatchPhoneState> build({
    required String diverId,
    required DateTime now,
    required String sitesHash,
  }) async {
    final settings = await _settingsFor(diverId);
    final open = await _drafts.openDraftFor(diverId);

    DateTime? inWaterSince;
    DateTime? lastSurfacedAt;
    if (open != null) {
      inWaterSince = fromWallClockUtc(open.entryTime ?? open.dateTime).toUtc();
    } else {
      final last = await _dives.getMostRecentDiveTimes(
        diverId: diverId,
        notAfter: asWallClockUtc(now.toLocal()),
      );
      lastSurfacedAt = last?.effectiveExitInstant;
    }

    final noFly = await activeNoFlyStatus(
      _dives,
      diverId: diverId,
      preset: settings.noFlyPreset,
      now: now.toUtc(),
    );

    return WatchPhoneState(
      enabled: true,
      diverName: await _diverName(diverId) ?? '',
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
}
