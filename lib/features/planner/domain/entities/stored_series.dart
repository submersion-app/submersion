import 'package:equatable/equatable.dart';

import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/plan_setting_group.dart';

/// One dive of a saved repetitive series (issue #3565): its plan and what
/// places it in the series. What it carries in from the dive before is
/// derived when it is opened, never stored.
class StoredSeriesDive extends Equatable {
  /// Longest [name], so a chip in the planner's navigator stays a chip, in
  /// characters as a text field counts them (grapheme clusters).
  static const maxNameLength = 40;

  /// [raw] as a dive's [name] is kept: trimmed, and null when blank, so the
  /// dive goes by its letter. The planner's name field and an agent's write
  /// both keep a name this way.
  static String? nameOf(String raw) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  final DivePlan plan;

  /// The diver's own name for the dive; null = shown by its letter.
  final String? name;

  /// Each tank's counterpart in the dive before, or in the followed dive for
  /// the first dive, keyed by this dive's tank id.
  final Map<String, String> sourceTankIds;
  final Set<String> pinnedTankIds;

  /// See `PlanSeriesDive.fixedStart`.
  final bool fixedStart;

  /// See `PlanSeriesDive.settingOverrides`.
  final Set<PlanSettingGroup> settingOverrides;

  /// What the saved-plans list shows for the dive.
  final double? summaryMaxDepth;
  final int? summaryRuntimeSeconds;
  final int? summaryTtsSeconds;

  /// The runtime the dive's own table prints, in whole minutes (#5240).
  final int? summaryPrintedRuntimeMinutes;

  const StoredSeriesDive({
    required this.plan,
    this.name,
    this.sourceTankIds = const {},
    this.pinnedTankIds = const {},
    this.fixedStart = false,
    this.settingOverrides = const {},
    this.summaryMaxDepth,
    this.summaryRuntimeSeconds,
    this.summaryTtsSeconds,
    this.summaryPrintedRuntimeMinutes,
  });

  StoredSeriesDive copyWith({
    DivePlan? plan,
    String? name,
    bool clearName = false,
    Map<String, String>? sourceTankIds,
    Set<String>? pinnedTankIds,
    bool? fixedStart,
    Set<PlanSettingGroup>? settingOverrides,
    double? summaryMaxDepth,
    int? summaryRuntimeSeconds,
    int? summaryTtsSeconds,
    int? summaryPrintedRuntimeMinutes,
  }) {
    return StoredSeriesDive(
      plan: plan ?? this.plan,
      name: clearName ? null : (name ?? this.name),
      sourceTankIds: sourceTankIds ?? this.sourceTankIds,
      pinnedTankIds: pinnedTankIds ?? this.pinnedTankIds,
      fixedStart: fixedStart ?? this.fixedStart,
      settingOverrides: settingOverrides ?? this.settingOverrides,
      summaryMaxDepth: summaryMaxDepth ?? this.summaryMaxDepth,
      summaryRuntimeSeconds:
          summaryRuntimeSeconds ?? this.summaryRuntimeSeconds,
      summaryTtsSeconds: summaryTtsSeconds ?? this.summaryTtsSeconds,
      summaryPrintedRuntimeMinutes:
          summaryPrintedRuntimeMinutes ?? this.summaryPrintedRuntimeMinutes,
    );
  }

  @override
  List<Object?> get props => [
    plan,
    name,
    sourceTankIds,
    pinnedTankIds,
    fixedStart,
    settingOverrides,
    summaryMaxDepth,
    summaryRuntimeSeconds,
    summaryTtsSeconds,
    summaryPrintedRuntimeMinutes,
  ];
}

/// A saved repetitive series: its dives in order and the logged dive it
/// follows, if any.
class StoredSeries extends Equatable {
  final String id;
  final String name;
  final String? diverId;
  final String? followedDiveId;
  final List<StoredSeriesDive> dives;

  /// The source series depended on a logged dive excluded from the file.
  final bool startingExposureOmitted;

  const StoredSeries({
    required this.id,
    required this.name,
    this.diverId,
    this.startingExposureOmitted = false,
    this.followedDiveId,
    required this.dives,
  });

  StoredSeries copyWith({
    String? id,
    String? name,
    String? diverId,
    String? followedDiveId,
    bool clearFollowedDiveId = false,
    List<StoredSeriesDive>? dives,
  }) {
    return StoredSeries(
      id: id ?? this.id,
      name: name ?? this.name,
      diverId: diverId ?? this.diverId,
      startingExposureOmitted: startingExposureOmitted,
      followedDiveId: clearFollowedDiveId
          ? null
          : (followedDiveId ?? this.followedDiveId),
      dives: dives ?? this.dives,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    diverId,
    followedDiveId,
    startingExposureOmitted,
    dives,
  ];
}
