import 'package:equatable/equatable.dart';

/// That this device saved a dive to Apple Health (issue #2931), and which
/// version of it.
///
/// Kept on this device only: Apple Health belongs to an Apple ID, not to a
/// Submersion library, so another device's record says nothing about the
/// Health store here. A missing or stale record is harmless, since a save
/// replaces the dive's earlier workout rather than adding one.
class HealthExportRecord extends Equatable {
  const HealthExportRecord({
    required this.diveId,
    required this.workoutUuid,
    required this.syncVersion,
    required this.exportedAt,
    this.diverId,
    this.energyRevision,
    this.workoutVersion,
    this.mayHoldEnergy = false,
    this.energyOmitted = false,
  });

  final String diveId;
  final String workoutUuid;

  /// The dive's version when it was saved (see `healthExportRowVersion`).
  final int syncVersion;
  // Track local revisions separately so an energy-only replacement cannot
  // mask a later edit to the dive or site on another device.
  final String? energyRevision;
  final int? workoutVersion;

  /// Whether Health may hold active energy Submersion saved for the dive.
  /// Stays true until a save that was allowed to delete it.
  final bool mayHoldEnergy;

  /// Whether the workout lacks the dive's calories as they are here, so it is
  /// due again once Submersion may save energy. Either it was not allowed to,
  /// or Health kept the workout of a later edit, with that one's calories,
  /// which has yet to sync to this device.
  final bool energyOmitted;
  final DateTime exportedAt;

  /// The diver the dive belonged to when it was saved, so a sweep with the
  /// switch off can still tell that it moved to another diver. Null for an
  /// entry saved before this was kept.
  final String? diverId;

  HealthExportRecord copyWith({
    String? diveId,
    String? workoutUuid,
    int? syncVersion,
    DateTime? exportedAt,
    String? diverId,
    String? Function()? energyRevision,
    int? workoutVersion,
    bool? mayHoldEnergy,
    bool? energyOmitted,
  }) => HealthExportRecord(
    diveId: diveId ?? this.diveId,
    workoutUuid: workoutUuid ?? this.workoutUuid,
    syncVersion: syncVersion ?? this.syncVersion,
    exportedAt: exportedAt ?? this.exportedAt,
    diverId: diverId ?? this.diverId,
    energyRevision: energyRevision == null
        ? this.energyRevision
        : energyRevision(),
    workoutVersion: workoutVersion ?? this.workoutVersion,
    mayHoldEnergy: mayHoldEnergy ?? this.mayHoldEnergy,
    energyOmitted: energyOmitted ?? this.energyOmitted,
  );

  /// Whether the dive's calories need another look, now that their inputs
  /// are at [revision]. Without permission ([canSaveEnergy]) energy already
  /// in Health can be neither replaced nor deleted, so it waits for that.
  bool isEnergyDue(String? revision, {required bool canSaveEnergy}) {
    if (canSaveEnergy) return energyOmitted || energyRevision != revision;
    return !mayHoldEnergy && energyRevision != revision;
  }

  Map<String, Object> toJson() => {
    'workoutUuid': workoutUuid,
    'syncVersion': syncVersion,
    'exportedAt': exportedAt.millisecondsSinceEpoch,
    'diverId': ?diverId,
    'energyRevision': ?energyRevision,
    'workoutVersion': ?workoutVersion,
    if (mayHoldEnergy) 'mayHoldEnergy': true,
    if (energyOmitted) 'energyOmitted': true,
  };

  /// Null for an entry this build cannot read.
  static HealthExportRecord? fromJson(String diveId, Object? json) {
    if (json is! Map) return null;
    final uuid = json['workoutUuid'];
    final version = json['syncVersion'];
    final at = json['exportedAt'];
    final diver = json['diverId'];
    final revision = json['energyRevision'];
    final nativeVersion = json['workoutVersion'];
    if (uuid is! String || version is! int || at is! int) return null;
    return HealthExportRecord(
      diveId: diveId,
      workoutUuid: uuid,
      syncVersion: version,
      exportedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      diverId: diver is String ? diver : null,
      energyRevision: revision is String ? revision : null,
      workoutVersion: nativeVersion is int ? nativeVersion : null,
      mayHoldEnergy: json['mayHoldEnergy'] == true,
      energyOmitted: json['energyOmitted'] == true,
    );
  }

  @override
  List<Object?> get props => [
    diveId,
    workoutUuid,
    syncVersion,
    exportedAt,
    diverId,
    energyRevision,
    workoutVersion,
    mayHoldEnergy,
    energyOmitted,
  ];
}
