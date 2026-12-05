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
  });

  final String diveId;
  final String workoutUuid;

  /// The dive's version when it was saved (see `healthExportRowVersion`).
  final int syncVersion;
  final DateTime exportedAt;

  HealthExportRecord copyWith({
    String? diveId,
    String? workoutUuid,
    int? syncVersion,
    DateTime? exportedAt,
  }) => HealthExportRecord(
    diveId: diveId ?? this.diveId,
    workoutUuid: workoutUuid ?? this.workoutUuid,
    syncVersion: syncVersion ?? this.syncVersion,
    exportedAt: exportedAt ?? this.exportedAt,
  );

  Map<String, Object> toJson() => {
    'workoutUuid': workoutUuid,
    'syncVersion': syncVersion,
    'exportedAt': exportedAt.millisecondsSinceEpoch,
  };

  /// Null for an entry this build cannot read.
  static HealthExportRecord? fromJson(String diveId, Object? json) {
    if (json is! Map) return null;
    final uuid = json['workoutUuid'];
    final version = json['syncVersion'];
    final at = json['exportedAt'];
    if (uuid is! String || version is! int || at is! int) return null;
    return HealthExportRecord(
      diveId: diveId,
      workoutUuid: uuid,
      syncVersion: version,
      exportedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    );
  }

  @override
  List<Object?> get props => [diveId, workoutUuid, syncVersion, exportedAt];
}
