import 'package:equatable/equatable.dart';

import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

/// What the diver's surface time says at one moment.
enum SurfacePhase {
  /// A flying restriction is in force.
  noFly,

  /// The restriction is over and the last dive still counts.
  clear,

  /// A dive is in progress.
  inWater,

  /// No dive in the last [NoFlyService.lookback].
  none,
}

/// The active diver's surface interval and flying restriction, for showing
/// outside the app. All times are true UTC instants.
class SurfaceStatus extends Equatable {
  static const empty = SurfaceStatus();

  /// When the last finished dive ended.
  final DateTime? lastDiveEnd;

  /// [lastDiveEnd] by the clock of the dive site alone. It stays put when the
  /// phone changes zone, so it tells one dive from the next.
  final DateTime? lastDiveSiteEnd;

  /// The restriction in force. Null during a dive: its deadline would move
  /// with the clock until the diver surfaces.
  final NoFlyStatus? noFly;

  /// When the dive in progress began, or null out of the water.
  final DateTime? inWaterSince;

  const SurfaceStatus({
    this.lastDiveEnd,
    DateTime? lastDiveSiteEnd,
    this.noFly,
    this.inWaterSince,
  }) : lastDiveSiteEnd = lastDiveSiteEnd ?? lastDiveEnd;

  SurfacePhase phaseAt(DateTime now) {
    if (inWaterSince != null) return SurfacePhase.inWater;
    if (noFly?.isActiveAt(now) ?? false) return SurfacePhase.noFly;
    final end = lastDiveEnd;
    return end != null && now.difference(end) < NoFlyService.lookback
        ? SurfacePhase.clear
        : SurfacePhase.none;
  }

  SurfaceStatus copyWith({
    DateTime? Function()? lastDiveEnd,
    DateTime? Function()? lastDiveSiteEnd,
    NoFlyStatus? Function()? noFly,
    DateTime? Function()? inWaterSince,
  }) => SurfaceStatus(
    lastDiveEnd: lastDiveEnd == null ? this.lastDiveEnd : lastDiveEnd(),
    lastDiveSiteEnd: lastDiveSiteEnd == null
        ? this.lastDiveSiteEnd
        : lastDiveSiteEnd(),
    noFly: noFly == null ? this.noFly : noFly(),
    inWaterSince: inWaterSince == null ? this.inWaterSince : inWaterSince(),
  );

  @override
  List<Object?> get props => [
    lastDiveEnd,
    lastDiveSiteEnd,
    noFly,
    inWaterSince,
  ];
}
