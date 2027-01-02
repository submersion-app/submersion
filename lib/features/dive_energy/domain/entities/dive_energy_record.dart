import 'package:equatable/equatable.dart';

/// The origin of an active-energy value.
enum DiveEnergyProvenance { measured, imported, estimated, manual }

/// One energy candidate for a dive.
///
/// A dive may keep more than one candidate. The repository resolves them in
/// the order manual, measured, imported, estimated, so recalculation can
/// replace only estimates without losing a value from a device or an app.
class DiveEnergyRecord extends Equatable {
  const DiveEnergyRecord({
    required this.id,
    required this.diveId,
    required this.candidateKey,
    required this.activeKilocalories,
    required this.provenance,
    this.method,
    this.algorithmVersion,
    this.inputs = const {},
    this.parameters = const {},
    this.sourceId,
    this.sourceName,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String diveId;
  final String candidateKey;
  final double activeKilocalories;
  final DiveEnergyProvenance provenance;
  final String? method;
  final String? algorithmVersion;
  final Map<String, Object?> inputs;
  final Map<String, Object?> parameters;

  /// Identifier supplied by the external source, such as an Apple Health
  /// workout UUID. It is never used to overwrite a record owned by that app.
  final String? sourceId;
  final String? sourceName;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  DiveEnergyRecord copyWith({
    String? id,
    String? diveId,
    String? candidateKey,
    double? activeKilocalories,
    DiveEnergyProvenance? provenance,
    String? method,
    String? algorithmVersion,
    Map<String, Object?>? inputs,
    Map<String, Object?>? parameters,
    String? sourceId,
    String? sourceName,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => DiveEnergyRecord(
    id: id ?? this.id,
    diveId: diveId ?? this.diveId,
    candidateKey: candidateKey ?? this.candidateKey,
    activeKilocalories: activeKilocalories ?? this.activeKilocalories,
    provenance: provenance ?? this.provenance,
    method: method ?? this.method,
    algorithmVersion: algorithmVersion ?? this.algorithmVersion,
    inputs: inputs ?? this.inputs,
    parameters: parameters ?? this.parameters,
    sourceId: sourceId ?? this.sourceId,
    sourceName: sourceName ?? this.sourceName,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    diveId,
    candidateKey,
    activeKilocalories,
    provenance,
    method,
    algorithmVersion,
    inputs,
    parameters,
    sourceId,
    sourceName,
    createdAt,
    updatedAt,
  ];
}
