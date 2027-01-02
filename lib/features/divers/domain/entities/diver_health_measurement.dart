import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';

/// A synchronized body measurement belonging to one diver profile.
class DiverHealthMeasurement extends Equatable {
  const DiverHealthMeasurement({
    required this.id,
    required this.diverId,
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
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String diverId;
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
  final DateTime createdAt;
  final DateTime updatedAt;

  @override
  List<Object?> get props => [
    id,
    diverId,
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
    createdAt,
    updatedAt,
  ];
}
