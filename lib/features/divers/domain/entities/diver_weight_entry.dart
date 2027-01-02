import 'package:equatable/equatable.dart';

/// A dated body-mass measurement for a diver (weight prediction, v104).
///
/// Entries form a history: the newest drives predictions and profile
/// display, while the entry nearest a dive's date calibrates that dive's
/// buoyancy observation.
class DiverWeightEntry extends Equatable {
  final String id;
  final String diverId;
  final DateTime measuredAt;
  final double weightKg;
  final double? heightCm;

  /// Measured body fat as a percentage, 3 to 60 (issue #4525). Null when
  /// not measured: the weight prediction then estimates it.
  final double? bodyFatPercent;

  /// Retained for future validated body-composition uses.
  final double? leanBodyMassKg;

  /// Null for legacy/manual rows. Imported rows expose their provenance.
  final String? sourceKind;
  final String? sourceId;
  final String? sourceName;
  final String? sourceDeviceId;
  final String? sourceUnit;
  final DateTime? sourceMeasuredAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const DiverWeightEntry({
    required this.id,
    required this.diverId,
    required this.measuredAt,
    required this.weightKg,
    this.heightCm,
    this.bodyFatPercent,
    this.leanBodyMassKg,
    this.sourceKind,
    this.sourceId,
    this.sourceName,
    this.sourceDeviceId,
    this.sourceUnit,
    this.sourceMeasuredAt,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Marks a parameter the caller did not name, so that [copyWith] can tell
  /// "leave it" from "clear it" for a value that may be taken back off.
  static const Object _unset = Object();

  /// [bodyFatPercent] is cleared by passing null and kept by leaving it
  /// out. The older optional fields keep theirs when given null.
  DiverWeightEntry copyWith({
    String? id,
    String? diverId,
    DateTime? measuredAt,
    double? weightKg,
    double? heightCm,
    Object? bodyFatPercent = _unset,
    Object? leanBodyMassKg = _unset,
    Object? sourceKind = _unset,
    Object? sourceId = _unset,
    Object? sourceName = _unset,
    Object? sourceDeviceId = _unset,
    Object? sourceUnit = _unset,
    Object? sourceMeasuredAt = _unset,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DiverWeightEntry(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      measuredAt: measuredAt ?? this.measuredAt,
      weightKg: weightKg ?? this.weightKg,
      heightCm: heightCm ?? this.heightCm,
      bodyFatPercent: identical(bodyFatPercent, _unset)
          ? this.bodyFatPercent
          // Any number: a whole-number literal is an int once the parameter
          // is no longer typed double.
          : (bodyFatPercent as num?)?.toDouble(),
      leanBodyMassKg: identical(leanBodyMassKg, _unset)
          ? this.leanBodyMassKg
          : (leanBodyMassKg as num?)?.toDouble(),
      sourceKind: identical(sourceKind, _unset)
          ? this.sourceKind
          : sourceKind as String?,
      sourceId: identical(sourceId, _unset)
          ? this.sourceId
          : sourceId as String?,
      sourceName: identical(sourceName, _unset)
          ? this.sourceName
          : sourceName as String?,
      sourceDeviceId: identical(sourceDeviceId, _unset)
          ? this.sourceDeviceId
          : sourceDeviceId as String?,
      sourceUnit: identical(sourceUnit, _unset)
          ? this.sourceUnit
          : sourceUnit as String?,
      sourceMeasuredAt: identical(sourceMeasuredAt, _unset)
          ? this.sourceMeasuredAt
          : sourceMeasuredAt as DateTime?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    measuredAt,
    weightKg,
    heightCm,
    bodyFatPercent,
    leanBodyMassKg,
    sourceKind,
    sourceId,
    sourceName,
    sourceDeviceId,
    sourceUnit,
    sourceMeasuredAt,
    createdAt,
    updatedAt,
  ];
}
