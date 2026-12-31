import 'package:equatable/equatable.dart';

/// A media item a run looked at, for applying confident matches together.
typedef RunAppliedItem = ({String mediaId, bool isVideo});

/// Where a Find species run for one dive stands (issue #4727).
enum DiveRunPhase { waiting, running, paused, finished, cancelled }

/// Why a run is paused.
enum DiveRunPause {
  /// The app went to the background; it carries on when the app is back.
  background,

  /// The device is too warm; it carries on when the diver says so.
  tooHot,
}

/// What a run came to, for the line the dive's card shows.
class DiveRunSummary extends Equatable {
  const DiveRunSummary({
    this.photos = 0,
    this.videos = 0,
    this.speciesTagged = 0,
    this.unreadable = 0,
    this.notOnDevice = 0,
    this.taggedSpeciesIds = const {},
    this.videosUnreadable = 0,
    this.videosNotOnDevice = 0,
  });

  /// Photos and videos looked at.
  final int photos;
  final int videos;

  /// Species the app tagged on its own.
  final int speciesTagged;

  /// Items that could not be opened or downloaded.
  final int unreadable;

  /// Items left out because they are not on this device and the diver
  /// chose to look only at what is (issue #5127).
  final int notOnDevice;

  /// The species tagged, where the run named them (a run over many dives,
  /// issue #5127), so a species tagged on several dives counts once.
  final Set<String> taggedSpeciesIds;

  /// The videos among [unreadable] and [notOnDevice], so a run over many
  /// dives can take only the photos' part of a run that looked at both
  /// (issue #5406).
  final int videosUnreadable;
  final int videosNotOnDevice;

  /// What the run came to on its photos alone: its videos, and the videos
  /// it could not open or left out, are not counted. The species it tagged
  /// stay, as tagged.
  DiveRunSummary photosOnly() => DiveRunSummary(
    photos: photos,
    speciesTagged: speciesTagged,
    unreadable: unreadable - videosUnreadable,
    notOnDevice: notOnDevice - videosNotOnDevice,
    taggedSpeciesIds: taggedSpeciesIds,
  );

  DiveRunSummary copyWith({
    int? photos,
    int? videos,
    int? speciesTagged,
    int? unreadable,
    int? notOnDevice,
    Set<String>? taggedSpeciesIds,
    int? videosUnreadable,
    int? videosNotOnDevice,
  }) => DiveRunSummary(
    photos: photos ?? this.photos,
    videos: videos ?? this.videos,
    speciesTagged: speciesTagged ?? this.speciesTagged,
    unreadable: unreadable ?? this.unreadable,
    notOnDevice: notOnDevice ?? this.notOnDevice,
    taggedSpeciesIds: taggedSpeciesIds ?? this.taggedSpeciesIds,
    videosUnreadable: videosUnreadable ?? this.videosUnreadable,
    videosNotOnDevice: videosNotOnDevice ?? this.videosNotOnDevice,
  );

  @override
  List<Object?> get props => [
    photos,
    videos,
    speciesTagged,
    unreadable,
    notOnDevice,
    taggedSpeciesIds,
    videosUnreadable,
    videosNotOnDevice,
  ];
}

/// One dive's run.
class DiveSpeciesRunState extends Equatable {
  const DiveSpeciesRunState({
    required this.diveId,
    this.phase = DiveRunPhase.waiting,
    this.pauseReason,
    this.total = 0,
    this.done = 0,
    this.summary = const DiveRunSummary(),
    this.fresh = false,
  });

  final String diveId;
  final DiveRunPhase phase;
  final DiveRunPause? pauseReason;

  /// Items in the run, and items finished.
  final int total;
  final int done;
  final DiveRunSummary summary;

  /// Whether the run is Check again (issue #4825): it looks at everything
  /// afresh, so only such a run stands in for one asked to (issue #5406).
  final bool fresh;

  bool get isActive =>
      phase == DiveRunPhase.waiting ||
      phase == DiveRunPhase.running ||
      phase == DiveRunPhase.paused;

  /// Whether the run is writing, or about to, so auto sync waits for it
  /// (issue #5406). Not while it waits for the diver to carry on after the
  /// device cooled down, which can take hours and writes nothing.
  bool get holdsAutoSync => isActive && pauseReason != DiveRunPause.tooHot;

  DiveSpeciesRunState copyWith({
    DiveRunPhase? phase,
    DiveRunPause? Function()? pauseReason,
    int? total,
    int? done,
    DiveRunSummary? summary,
  }) => DiveSpeciesRunState(
    diveId: diveId,
    phase: phase ?? this.phase,
    pauseReason: pauseReason == null ? this.pauseReason : pauseReason(),
    total: total ?? this.total,
    done: done ?? this.done,
    summary: summary ?? this.summary,
    fresh: fresh,
  );

  @override
  List<Object?> get props => [
    diveId,
    phase,
    pauseReason,
    total,
    done,
    summary,
    fresh,
  ];
}
