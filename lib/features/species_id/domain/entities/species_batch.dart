import 'package:equatable/equatable.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';

/// One dive of a run over many (issue #5127): its photos and videos, and
/// how many of them the run will look at with the installed model.
class PlannedDive extends Equatable {
  const PlannedDive({
    required this.diveId,
    required this.items,
    required this.toLookAt,
    this.videos = 0,
    this.only,
    this.diversOnly = 0,
  });

  final String diveId;

  /// Photos and videos of the dive, what its progress counts through; of
  /// a step ([only] set), those of its kind.
  final int items;

  /// Those not looked at with the installed model yet.
  final int toLookAt;

  /// Videos among [items], which a run over many dives looks at only once
  /// the photos of every dive are done (issue #5406).
  final int videos;

  /// The one kind a step of a run over many dives looks at, or null for
  /// both: a dive as planned, or one without videos.
  final MediaType? only;

  /// Those among [toLookAt] whose species are found already and that are
  /// only checked for divers (issue #5887).
  final int diversOnly;

  PlannedDive copyWith({
    String? diveId,
    int? items,
    int? toLookAt,
    int? videos,
    MediaType? Function()? only,
    int? diversOnly,
  }) => PlannedDive(
    diveId: diveId ?? this.diveId,
    items: items ?? this.items,
    toLookAt: toLookAt ?? this.toLookAt,
    videos: videos ?? this.videos,
    only: only == null ? this.only : only(),
    diversOnly: diversOnly ?? this.diversOnly,
  );

  @override
  List<Object?> get props => [
    diveId,
    items,
    toLookAt,
    videos,
    only,
    diversOnly,
  ];
}

/// The steps a run over many dives takes through [dives] (issue #5406): the
/// photos of every dive first, then the videos of those with any. A video
/// is scanned at roughly real time, so a dive with a few minutes of video
/// would otherwise hold back the photos of every dive after it.
///
/// A dive without videos stays as it is, and a step already split (a batch
/// carried on after a restart) is left alone.
List<PlannedDive> speciesBatchSteps(List<PlannedDive> dives) {
  if (!dives.any((d) => d.only == null && d.videos > 0)) return dives;
  final photos = <PlannedDive>[];
  final videos = <PlannedDive>[];
  for (final d in dives) {
    if (d.only == MediaType.video) {
      videos.add(d);
    } else if (d.only != null || d.videos == 0) {
      photos.add(d);
    } else {
      final photoCount = d.items - d.videos;
      // A dive with only videos takes part in the second pass alone.
      if (photoCount > 0) {
        photos.add(
          d.copyWith(
            items: photoCount,
            toLookAt: d.toLookAt < photoCount ? d.toLookAt : photoCount,
            videos: 0,
            only: () => MediaType.photo,
          ),
        );
      }
      videos.add(
        d.copyWith(
          items: d.videos,
          toLookAt: d.toLookAt < d.videos ? d.toLookAt : d.videos,
          only: () => MediaType.video,
        ),
      );
    }
  }
  return [...photos, ...videos];
}

/// What a run over many dives will do, counted before it starts.
class SpeciesBatchPlan extends Equatable {
  const SpeciesBatchPlan({
    this.dives = const [],
    this.notOnDevice = 0,
    this.divesAsked = 0,
    this.recheckDives = const [],
    this.recheckNotOnDevice = 0,
  });

  /// The dives with something to do, in the order they run.
  final List<PlannedDive> dives;

  /// Of the items to look at, those whose original is not on this device.
  final int notOnDevice;

  /// Dives asked about, for the counting progress.
  final int divesAsked;

  /// Every dive with a photo or video, each looked at in full: what
  /// looking at everything again, as Check again does on one dive, would
  /// run over.
  final List<PlannedDive> recheckDives;

  /// Of all those items, the ones whose original is not on this device.
  final int recheckNotOnDevice;

  int get toLookAt => dives.fold(0, (sum, d) => sum + d.toLookAt);

  /// Those among [toLookAt] only checked for divers (issue #5887).
  int get diversOnly => dives.fold(0, (sum, d) => sum + d.diversOnly);
  int get items => dives.fold(0, (sum, d) => sum + d.items);
  bool get isEmpty => dives.isEmpty;

  /// Whether some photos or videos are already looked at, so looking at
  /// them again would do more than this plan does.
  bool get canRecheck =>
      recheckDives.fold(0, (sum, d) => sum + d.items) > toLookAt;

  /// The plan for looking at every photo and video again.
  SpeciesBatchPlan get recheck => SpeciesBatchPlan(
    dives: recheckDives,
    notOnDevice: recheckNotOnDevice,
    divesAsked: divesAsked,
  );

  SpeciesBatchPlan copyWith({
    List<PlannedDive>? dives,
    int? notOnDevice,
    int? divesAsked,
    List<PlannedDive>? recheckDives,
    int? recheckNotOnDevice,
  }) => SpeciesBatchPlan(
    dives: dives ?? this.dives,
    notOnDevice: notOnDevice ?? this.notOnDevice,
    divesAsked: divesAsked ?? this.divesAsked,
    recheckDives: recheckDives ?? this.recheckDives,
    recheckNotOnDevice: recheckNotOnDevice ?? this.recheckNotOnDevice,
  );

  @override
  List<Object?> get props => [
    dives,
    notOnDevice,
    divesAsked,
    recheckDives,
    recheckNotOnDevice,
  ];
}

/// Where a run over many dives stands.
enum SpeciesBatchPhase { running, finished, cancelled }

/// A run over many dives (issue #5127). The dive in progress has its own
/// state in the dive's run; this holds what the finished dives came to.
class SpeciesBatchRunState extends Equatable {
  const SpeciesBatchRunState({
    this.phase = SpeciesBatchPhase.running,
    required this.diveCount,
    this.divesDone = 0,
    required this.itemsPlanned,
    this.itemsDone = 0,
    this.currentDiveId,
    this.currentPlanned = 0,
    this.summary = const DiveRunSummary(),
    this.stopping = false,
  });

  final SpeciesBatchPhase phase;
  final int diveCount;
  final int divesDone;

  /// Photos and videos of the planned dives, less what finished dives left
  /// out (not on this device), so the bar never runs past its end.
  final int itemsPlanned;

  /// Photos and videos of the finished dives.
  final int itemsDone;

  /// The dive in progress, and how many items its plan counted.
  final String? currentDiveId;
  final int currentPlanned;

  /// What the finished dives came to, added up.
  final DiveRunSummary summary;

  /// Cancelled, and ending once the item in progress is done: what is
  /// shown meanwhile, so Cancel is seen to have worked.
  final bool stopping;

  bool get isActive => phase == SpeciesBatchPhase.running;

  SpeciesBatchRunState copyWith({
    SpeciesBatchPhase? phase,
    int? divesDone,
    int? itemsPlanned,
    int? itemsDone,
    String? Function()? currentDiveId,
    int? currentPlanned,
    DiveRunSummary? summary,
    bool? stopping,
  }) => SpeciesBatchRunState(
    phase: phase ?? this.phase,
    diveCount: diveCount,
    divesDone: divesDone ?? this.divesDone,
    itemsPlanned: itemsPlanned ?? this.itemsPlanned,
    itemsDone: itemsDone ?? this.itemsDone,
    currentDiveId: currentDiveId == null ? this.currentDiveId : currentDiveId(),
    currentPlanned: currentPlanned ?? this.currentPlanned,
    summary: summary ?? this.summary,
    stopping: stopping ?? this.stopping,
  );

  @override
  List<Object?> get props => [
    stopping,
    phase,
    diveCount,
    divesDone,
    itemsPlanned,
    itemsDone,
    currentDiveId,
    currentPlanned,
    summary,
  ];
}

/// The progress line of a run over many dives: the batch's state with the
/// dive in progress folded in.
class SpeciesBatchProgress extends Equatable {
  const SpeciesBatchProgress({
    required this.diveNumber,
    required this.diveCount,
    required this.itemsDone,
    required this.itemsTotal,
    this.pauseReason,
    this.paused = false,
    this.stopping = false,
  });

  /// The dive in progress, counted from 1, or the next one while the batch
  /// hands it over; the dives done once the batch ended.
  final int diveNumber;
  final int diveCount;
  final int itemsDone;
  final int itemsTotal;
  final bool paused;
  final DiveRunPause? pauseReason;

  /// Cancelled, ending after the item in progress.
  final bool stopping;

  /// Between 0 and 1.
  double get fraction =>
      itemsTotal == 0 ? 0 : (itemsDone / itemsTotal).clamp(0.0, 1.0);

  SpeciesBatchProgress copyWith({
    int? diveNumber,
    int? diveCount,
    int? itemsDone,
    int? itemsTotal,
    bool? paused,
    DiveRunPause? Function()? pauseReason,
    bool? stopping,
  }) => SpeciesBatchProgress(
    diveNumber: diveNumber ?? this.diveNumber,
    diveCount: diveCount ?? this.diveCount,
    itemsDone: itemsDone ?? this.itemsDone,
    itemsTotal: itemsTotal ?? this.itemsTotal,
    paused: paused ?? this.paused,
    pauseReason: pauseReason == null ? this.pauseReason : pauseReason(),
    stopping: stopping ?? this.stopping,
  );

  /// Folds the dive in progress ([current]) into [batch].
  factory SpeciesBatchProgress.of(
    SpeciesBatchRunState batch,
    DiveSpeciesRunState? current,
  ) {
    final running = current != null && batch.currentDiveId != null;
    // The dive's own total replaces what its plan counted once known: it
    // leaves out what is not on this device.
    final known = running && current.phase != DiveRunPhase.waiting;
    final total =
        batch.itemsPlanned - (known ? batch.currentPlanned - current.total : 0);
    final done = batch.itemsDone + (known ? current.done : 0);
    return SpeciesBatchProgress(
      // The dive in progress, or the next while one is handed over (the
      // first waits for the batch to be kept for a restart): never "Dive 0".
      diveNumber:
          batch.currentDiveId != null ||
              (batch.isActive && batch.divesDone < batch.diveCount)
          ? batch.divesDone + 1
          : batch.divesDone,
      diveCount: batch.diveCount,
      itemsDone: done,
      itemsTotal: total < done ? done : total,
      paused: running && current.phase == DiveRunPhase.paused,
      pauseReason: running ? current.pauseReason : null,
      stopping: batch.stopping,
    );
  }

  @override
  List<Object?> get props => [
    diveNumber,
    diveCount,
    itemsDone,
    itemsTotal,
    paused,
    pauseReason,
    stopping,
  ];
}

/// Adds [b] to [a], for the batch's summary. A species tagged on several
/// dives counts once; a dive's run that did not name its species (one the
/// diver started from its card) adds its count as it is.
DiveRunSummary addSummaries(DiveRunSummary a, DiveRunSummary b) {
  int unnamed(DiveRunSummary s) => s.speciesTagged - s.taggedSpeciesIds.length;
  final ids = {...a.taggedSpeciesIds, ...b.taggedSpeciesIds};
  return DiveRunSummary(
    photos: a.photos + b.photos,
    videos: a.videos + b.videos,
    speciesTagged: ids.length + unnamed(a) + unnamed(b),
    unreadable: a.unreadable + b.unreadable,
    notOnDevice: a.notOnDevice + b.notOnDevice,
    taggedSpeciesIds: ids,
    videosUnreadable: a.videosUnreadable + b.videosUnreadable,
    videosNotOnDevice: a.videosNotOnDevice + b.videosNotOnDevice,
  );
}

/// Photos and videos added since Home last offered them, not yet checked
/// for species (issue #5127): what Home's hint offers to look at.
class SpeciesNewMedia extends Equatable {
  const SpeciesNewMedia({required this.diveIds, required this.items});

  /// The dives with something to look at, newest first.
  final List<String> diveIds;

  /// The photos and videos to look at in them.
  final int items;

  @override
  List<Object?> get props => [diveIds, items];
}
