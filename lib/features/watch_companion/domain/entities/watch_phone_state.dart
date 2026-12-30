import 'dart:convert';

import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

/// What the phone tells the watch about the diver the watch is bound to
/// (issue #637, wire format 1).
///
/// Every instant here is a true instant. Dive times are stored as wall
/// clock digits flagged UTC, so they are converted with `fromWallClockUtc`
/// before they reach this class.
class WatchPhoneState extends Equatable {
  const WatchPhoneState({
    required this.enabled,
    required this.diverName,
    this.diverId,
    required this.computedAt,
    this.inWaterSince,
    this.lastSurfacedAt,
    this.noFlyUntil,
    this.noFlyCategory,
    required this.noFlyPreset,
    required this.distanceUnit,
    required this.timeFormat,
    required this.sitesHash,
  });

  /// A state that says the link is switched off, so the watch stops
  /// showing a diver's values.
  const WatchPhoneState.disabled({required DateTime now})
    : this(
        enabled: false,
        diverName: '',
        computedAt: now,
        noFlyPreset: NoFlyPreset.standard,
        distanceUnit: DistanceUnit.kilometers,
        timeFormat: TimeFormat.twentyFourHour,
        sitesHash: '',
      );

  /// False when the link is switched off on the phone.
  final bool enabled;
  final String diverName;

  /// Which diver the state is about, so the watch can tell when the link
  /// has been moved to another: the phone keeps only its latest state, so
  /// the "off" in between may never reach the watch. Null when the link is
  /// off.
  final String? diverId;

  /// When these values were worked out, so the watch can say how old they
  /// are and tell them from its own newer marks.
  final DateTime computedAt;

  /// The entry of the diver's open dive, if one is open.
  final DateTime? inWaterSince;

  /// The end of the diver's last dive, when none is open.
  final DateTime? lastSurfacedAt;
  final DateTime? noFlyUntil;
  final NoFlyCategory? noFlyCategory;

  /// Sent so the watch can estimate a no-fly time for a dive it marked
  /// before the phone has heard of it.
  final NoFlyPreset noFlyPreset;
  final DistanceUnit distanceUnit;
  final TimeFormat timeFormat;

  /// The hash of the site list the watch should hold.
  final String sitesHash;

  static const wireVersion = 1;

  /// Instants as whole seconds since 1970; an absent value has no key.
  Map<String, Object?> toJson() => {
    'v': wireVersion,
    'enabled': enabled,
    'diverName': diverName,
    if (diverId != null) 'diverId': diverId,
    'computedAt': _seconds(computedAt),
    if (inWaterSince != null) 'inWaterSince': _seconds(inWaterSince!),
    if (lastSurfacedAt != null) 'lastSurfacedAt': _seconds(lastSurfacedAt!),
    if (noFlyUntil != null) 'noFlyUntil': _seconds(noFlyUntil!),
    if (noFlyCategory != null) 'noFlyCategory': noFlyCategory!.name,
    'noFlyPreset': noFlyPreset.name,
    'distanceUnit': distanceUnit.name,
    'timeFormat': timeFormat == TimeFormat.twelveHour ? 'h12' : 'h24',
    'sitesHash': sitesHash,
  };

  String toJsonString() => jsonEncode(toJson());

  static int _seconds(DateTime instant) =>
      instant.toUtc().millisecondsSinceEpoch ~/ 1000;

  @override
  List<Object?> get props => [
    enabled,
    diverName,
    diverId,
    computedAt,
    inWaterSince,
    lastSurfacedAt,
    noFlyUntil,
    noFlyCategory,
    noFlyPreset,
    distanceUnit,
    timeFormat,
    sitesHash,
  ];
}
