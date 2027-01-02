import 'package:equatable/equatable.dart';

/// A body measurement read from a platform health store.
///
/// [value] is normalized to the unit named by [canonicalUnit], while
/// [sourceUnit] preserves what the platform returned. Keeping both makes a
/// re-import reproducible and lets the UI explain where an effective value
/// came from without depending on the active diver unit settings.
enum HealthBodyMeasurementType {
  bodyMass,
  bodyFatPercentage,
  height,
  leanBodyMass,
}

class HealthBodyMeasurement extends Equatable {
  const HealthBodyMeasurement({
    required this.id,
    required this.type,
    required this.value,
    required this.canonicalUnit,
    required this.sourceUnit,
    required this.measuredAt,
    required this.endedAt,
    required this.sourceId,
    required this.sourceName,
    required this.sourceDeviceId,
    this.deviceModel,
    this.sourceKind = 'appleHealth',
  });

  /// Stable platform sample identifier, namespaced with the metric and diver.
  final String id;
  final HealthBodyMeasurementType type;
  final double value;
  final String canonicalUnit;
  final String sourceUnit;
  final DateTime measuredAt;
  final DateTime endedAt;
  final String sourceId;
  final String sourceName;
  final String sourceDeviceId;
  final String? deviceModel;
  final String sourceKind;

  @override
  List<Object?> get props => [
    id,
    type,
    value,
    canonicalUnit,
    sourceUnit,
    measuredAt,
    endedAt,
    sourceId,
    sourceName,
    sourceDeviceId,
    deviceModel,
    sourceKind,
  ];
}
