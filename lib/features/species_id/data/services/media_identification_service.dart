import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/repositories/diver_mark_repository.dart';
import 'package:submersion/features/species_id/data/repositories/diver_track_repository.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/background_holds.dart';
import 'package:submersion/features/species_id/data/services/crop_naming.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/memory_readout.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/species_item_timing.dart';
import 'package:submersion/features/species_id/data/services/video_crop_capper.dart';
import 'package:submersion/features/species_id/data/services/video_diver_tracking.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/naming_bars.dart';
import 'package:submersion/features/species_id/domain/entities/naming_level.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/services/naming_levels.dart';
import 'package:submersion/features/species_id/domain/services/region_grid.dart';
import 'package:submersion/features/species_id/domain/services/species_namer.dart';
import 'package:submersion/features/species_id/domain/services/video_crop_cap.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';
import 'package:submersion/features/species_id/domain/services/video_identification_rules.dart';
import 'package:submersion/features/species_id/domain/services/video_scan_order.dart';
import 'package:submersion/features/species_id/domain/services/video_tracker.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';

part 'media_identification_ahead.dart';
part 'media_identification_carry_on.dart';
part 'media_identification_decision_writes.dart';
part 'media_identification_divers.dart';
part 'media_identification_fresh.dart';
part 'media_identification_original.dart';
part 'media_identification_queue.dart';
part 'media_identification_readiness.dart';
part 'media_identification_reads.dart';
part 'media_identification_run_lane.dart';
part 'media_identification_video.dart';
part 'media_identification_video_divers.dart';

/// The image to analyse: a readable file, or its bytes.
class IdentificationImage {
  const IdentificationImage.path(String this.path) : bytes = null;
  const IdentificationImage.bytes(Uint8List this.bytes) : path = null;

  final String? path;
  final Uint8List? bytes;
}

/// Finds the animals in photos as they are opened, names them, and keeps
/// what it found (issue #4668).
///
/// One analysis at a time, newest request first: the photo the diver is
/// looking at now matters more than the one they swiped past. Never throws:
/// a photo that cannot be read or analysed simply has no suggestions, and is
/// tried again the next time it is opened.
/// What [MediaIdentificationService.liveNaming] gives a camera.
typedef LiveNaming = ({
  Future<VisionAnalysis> Function(Uint8List jpeg) analyze,
  Future<List<PackCandidate?>> Function(List<VisionDetection> found) name,
});

class MediaIdentificationService {
  MediaIdentificationService({
    required VisionEngine engine,
    required Future<LoadedPack?> Function() loadPack,
    required MediaIdentificationRepository identifications,
    required IdentificationEmbeddingRepository embeddings,
    required IdentificationCropStore crops,
    DiverMarkRepository? divers,
    DiverTrackRepository? diverTracks,
    required Future<IdentificationImage?> Function(MediaItem item) resolveImage,
    Future<VideoFileReader?> Function(MediaItem item)? resolveVideo,
    Future<VideoFileReader?> Function(MediaItem item)? resolveStoredVideo,
    OriginalScanRecord? originalScans,
    bool Function(MediaItem item)? originalPlayable,
    void Function()? Function(MediaItem item)? holdVideo,
    BackgroundHolds? holds,
    bool Function()? isForeground,
    Duration holdQuiet = const Duration(seconds: 3),
    Duration aheadKeptFor = const Duration(seconds: 10),
    required Future<List<TaggedSpecies>> Function(String mediaId) taggedSpecies,
    required bool Function() enabled,
    bool Function()? runEnabled,
    bool Function()? videoRuns,
    int Function()? databaseGeneration,
    DateTime Function()? now,
    String Function()? newId,
    Duration idleUnload = const Duration(seconds: 60),
    MemoryReadout? memoryReadout,
    int firstVideoChunkMs = 2000,
    Future<void> Function(MediaItem item, int generation)? onItemSettled,
    Future<LevelInForce?> Function()? namingLevel,
    NamingLevel Function()? chosenLevel,
    Future<String?> Function()? deviceId,
    String Function()? newRunId,
    int? Function()? boxLimit,
  }) : _engine = engine,
       _divers = divers,
       _diverTracks = diverTracks,
       _loadPack = loadPack,
       _identifications = identifications,
       _embeddings = embeddings,
       _crops = crops,
       _resolveImage = resolveImage,
       _resolveVideo = resolveVideo ?? ((_) async => null),
       _resolveStoredVideo = resolveStoredVideo,
       _originalScans = originalScans,
       _originalPlayable = originalPlayable ?? ((_) => false),
       _holdVideo = holdVideo ?? ((_) => null),
       _holds = holds,
       _isForeground = isForeground ?? (() => false),
       _holdQuiet = holdQuiet,
       _aheadKeptFor = aheadKeptFor,
       _taggedSpecies = taggedSpecies,
       _enabled = enabled,
       _runEnabled = runEnabled ?? enabled,
       _videoRuns = videoRuns ?? (() => true),
       _databaseGeneration =
           databaseGeneration ?? (() => DatabaseService.instance.generation),
       _now = now ?? DateTime.now,
       _newId = newId ?? const Uuid().v4,
       _idleUnload = idleUnload,
       _memoryReadout = memoryReadout,
       _firstVideoChunkMs = firstVideoChunkMs,
       _onItemSettled = onItemSettled ?? ((_, _) async {}),
       _namingLevel = namingLevel ?? (() async => null),
       _chosenLevel = chosenLevel,
       _deviceId = deviceId ?? syncDeviceIdOrNull,
       _newRunId = newRunId ?? const Uuid().v4,
       _boxLimit = boxLimit ?? (() => null) {
    _holds?.addListener(_onHoldsChanged);
  }

  final VisionEngine _engine;
  final Future<LoadedPack?> Function() _loadPack;
  final MediaIdentificationRepository _identifications;
  final IdentificationEmbeddingRepository _embeddings;
  final IdentificationCropStore _crops;

  /// Each photo's check for divers (issue #5887); null checks none.
  final DiverMarkRepository? _divers;

  /// Each video's check for divers and its diver tracks (issue #5887);
  /// null where divers in video are not looked for.
  final DiverTrackRepository? _diverTracks;
  final Future<IdentificationImage?> Function(MediaItem) _resolveImage;

  /// The file the player opened for a video, or null (issue #4675).
  final Future<VideoFileReader?> Function(MediaItem) _resolveVideo;

  /// A copy of a video already on this device, never downloaded, for a scan
  /// carried on in the background (issue #5334); null when the video has
  /// none. Without it a left video's scan stops, as it did before.
  final Future<VideoFileReader?> Function(MediaItem)? _resolveStoredVideo;

  /// Which scans read a server video's original (issue #6158); null knows
  /// of none.
  final OriginalScanRecord? _originalScans;

  /// Whether the player could open a video's original before scans were
  /// recorded, as it could a shared album's: a scan that is not in the
  /// record may have read it.
  final bool Function(MediaItem) _originalPlayable;

  /// Keeps the file a video is read from here while it is scanned, until
  /// the answer is called; null for a video nothing would remove.
  final void Function()? Function(MediaItem) _holdVideo;

  /// Videos whose original is being downloaded to be scanned: no scan
  /// nobody asked for starts on them ([OriginalScans.awaitOriginal]).
  final _awaitingOriginal = <String>{};

  /// Videos whose original this device could not decode when it was last to
  /// be scanned ([originalUnreadable]).
  final _unreadableOriginals = <String>{};

  /// What the diver is using now that background scans wait for (issue
  /// #5334); this service's live naming takes one while it lasts.
  final BackgroundHolds? _holds;

  /// Whether the app is in the foreground now. A background stop that
  /// surfaces once the app is back carries straight on rather than waiting
  /// for an [CarryOnLane.appResumed] that has already been and gone.
  final bool Function() _isForeground;

  /// How long carried-on scans wait after the last hold ends, so a diver
  /// pausing and playing does not restart a background chunk each time.
  final Duration _holdQuiet;
  Timer? _holdQuietTimer;
  void Function()? _liveRelease;

  /// The app went to the background under a carried-on scan: the lane
  /// waits for [CarryOnLane.appResumed].
  var _carryOnAway = false;

  /// The device grew too warm for a carried-on scan: none runs again for
  /// the life of this service.
  var _carryOnHot = false;
  final Future<List<TaggedSpecies>> Function(String) _taggedSpecies;
  final bool Function() _enabled;

  /// Whether a Find species run is served (issue #4727): the feature, not
  /// the identify-on-open toggle, since the diver asked for the run.
  final bool Function() _runEnabled;

  /// Whether videos are scanned here: not on the web, nor on Linux without
  /// `ffmpeg`, so there neither the viewer nor a Find species run reads a
  /// video.
  final bool Function() _videoRuns;

  /// Moves when another logbook is opened: what an analysis found for the
  /// one it started in is then dropped, not stored in the new one.
  final int Function() _databaseGeneration;
  final DateTime Function() _now;
  final String Function() _newId;
  final Duration _idleUnload;

  /// Logs memory after each stage, while debug mode is on; null logs
  /// nothing (the iPhone memory test, docs/developer/species-identification.md).
  final MemoryReadout? _memoryReadout;

  /// Called once an item is settled and its decisions reconciled: analysed,
  /// renamed, found to need nothing, or looked at with no model installed.
  /// Auto-apply hangs here (issue #4727), told the logbook the item was
  /// looked at in so it writes nothing once another is open. Its failure
  /// never fails the item.
  final Future<void> Function(MediaItem item, int generation) _onItemSettled;

  /// The naming level the diver chose, as the installed pack names at it,
  /// or null for the pack's own bars (issue #4721).
  final Future<LevelInForce?> Function() _namingLevel;

  /// The level the diver chose (issue #4876), so a run that kept its
  /// pack's naming bars reconciles at it with no pack installed. Null reads
  /// the level from [_namingLevel] alone.
  final NamingLevel Function()? _chosenLevel;

  /// This device's sync id, which a run records as its maker (issue #4876),
  /// or null when it cannot be read: the run then counts as this device's
  /// and is stamped before it first publishes.
  final Future<String?> Function() _deviceId;

  /// Drops the crops a video does not keep (issue #5032).
  late final _capper = VideoCropCapper(
    identifications: _identifications,
    crops: _crops,
    taggedSpecies: _taggedSpecies,
    deviceId: _deviceId,
  );

  /// A run id, minted when an analysis of a media starts (issue #4876).
  final String Function() _newRunId;

  /// The most animals one photo or video frame yields, the diver's choice,
  /// or null for the pack's own. A new limit applies to what is looked at
  /// next: media already analysed keep what they found.
  final int? Function() _boxLimit;

  final _log = LoggerService.forClass(MediaIdentificationService);

  /// Insertion-ordered (a map literal is a LinkedHashMap): the newest
  /// request is last.
  var _waiting = <String, _Job>{};

  /// A Find species run's requests (issue #4727), oldest first: served only
  /// when no viewer request waits, and never dropped by the viewer.
  var _runWaiting = <String, _Job>{};

  /// Scans carried on in the background (issue #5334), oldest first:
  /// served after every viewer request and before a run's.
  var _carryOnWaiting = <String, _Job>{};

  /// Media being settled for good: never carried on.
  final _settling = <String>{};

  /// Decision changes of one item, run one at a time.
  final _decisionWrites = _DecisionWrites();
  _Job? _running;

  /// Completes when the running job's work is over, whether or not its
  /// callers are answered yet: a video put back in the queue is not.
  Future<void>? _runningEnded;

  /// How far the running video's scan is, 0 to 1.
  double? _videoProgress;

  /// Video in a scan's first chunk after opening or a move (issue #4709).
  final int _firstVideoChunkMs;

  /// Where the diver last moved the playhead in each video being watched,
  /// by media id (issue #4709); dropped when the diver leaves the video.
  final _playheads = <String, PlayheadReport>{};
  var _playheadSequence = 0;

  /// The [PlayheadReport.sequence] a scan of each video last followed.
  final _followedPlayheads = <String, int>{};
  final _activity = StreamController<void>.broadcast();

  LoadedPack? _pack;
  String? _loadedModels;

  /// Counts the engine's loads, so a reload of the same models is told
  /// apart from the load before it.
  int _loads = 0;

  /// The load whose people detector failed (issue #5887): the engines turn
  /// it off until the models load again, so no photo is read for a diver
  /// check meanwhile.
  int? _peopleOffAt;

  /// What each engine holds, by the key a service loaded it under. The
  /// app's service and the Identify viewer's share one engine, so each
  /// sees the other's loads and unloads: models loaded with another box
  /// limit, or let go of, are loaded again before the next photo.
  static final _engineHolds = Expando<String>('vision models held');
  Timer? _idleTimer;
  var _disposed = false;

  /// The photo a run asks for next, until the one before it is with the
  /// engine; and that photo from then until its turn (issue #6264).
  _UpNext? _upNext;
  _UpNext? _ahead;

  /// How long a photo read ahead is kept for its turn, and stands for the
  /// one its turn would read: the diver can edit or move it meanwhile. As
  /// long as the engine keeps what it made of it (`keptFor`, in
  /// SubmersionVisionPlugin.swift).
  final Duration _aheadKeptFor;
  Timer? _aheadTimer;

  /// While above zero a pack change is under way: queued requests wait.
  var _paused = 0;

  /// Queues [item]. Completes when it has been analysed, named again, found
  /// to need nothing, or dropped.
  ///
  /// A [location] that arrives after the first request (the dive was still
  /// loading) is not lost: a queued request takes it, and one already
  /// running is followed by another that names the photo again.
  ///
  /// [byHand] is the diver asking (issue #4825): it runs whether or not
  /// photos are identified on opening. [fresh] is the diver asking for it
  /// again from the start: analysed whatever it needs, dismissals brought
  /// back ([reopenDismissed]), and nothing tagged by the app after it.
  ///
  /// [resolveVideo] reads a version of the video the diver picked by name
  /// (issue #6158), in place of the file the player holds.
  Future<void> request(
    MediaItem item, {
    GeoPoint? location,
    bool byHand = false,
    bool fresh = false,
    VideoResolver? resolveVideo,
  }) {
    if (_disposed) return Future<void>.value();
    if (byHand || fresh) _askedAgain(item.id);
    final running = _running;
    // The smaller copy picked by name never joins a scan of the original: it
    // starts over once that one has given way (issue #6158).
    if (resolveVideo != null &&
        running != null &&
        running.item.id == item.id &&
        running.readingOriginal) {
      fresh = true;
    }
    // A fresh request never joins the one running: it starts over after it.
    // Nor does any join one that is making way for the original.
    if (!fresh &&
        running != null &&
        !running.superseded &&
        running.item.id == item.id &&
        (location == null || location == running.location)) {
      // Back on a video whose scan was told to stop: it carries on, in a
      // fresh pass if it has already stopped (issue #4872).
      running.cancelled = false;
      // Asked by hand, it runs whether or not media are identified on
      // opening, revived or not.
      if (byHand) running.byHand = true;
      // A scan carried on in the background becomes the viewer's again
      // (issue #5334): it follows the playhead and is not held back by the
      // diver playing this very video. Started already, it still finishes
      // whether or not media are identified on opening.
      if (running.carryOn) {
        running
          ..carryOn = false
          ..byHand = true;
      }
      return running.done.future;
    }
    final carried = _takeOverCarryOn(item.id);
    final queued = _waiting.remove(item.id);
    // A later location replaces a queued one; the callers' future stays.
    final job = queued == null
        ? _Job.byViewer(
            item,
            location,
            _databaseGeneration(),
            byHand: byHand || fresh,
            fresh: fresh,
          )
        : queued.withLocation(
            location ?? queued.location,
            _databaseGeneration(),
            byHand: byHand || fresh,
            fresh: fresh,
          );
    if (byHand || fresh) job.asked = true;
    if (fresh || resolveVideo != null) {
      job
        ..pickedReader = resolveVideo
        ..original = false;
    }
    // In place of a scan carried on in the background (issue #5334): it is
    // that scan, started already, so leaving before it runs hands it back,
    // and it finishes whether or not media are identified on opening. It
    // keeps that scan's place for when the viewer has none yet, and a scan
    // asked for again from the start is still never tagged by the app.
    if (carried != null && !fresh) {
      job
        ..started = true
        ..byHand = true
        ..wasFresh = job.wasFresh || carried.wasFresh
        ..carriedOnLocation = carried.location;
      if (resolveVideo == null && carried.pickedReader != null) {
        job
          ..pickedReader = carried.pickedReader
          ..original = carried.original
          ..fresh = carried.fresh;
      }
    }
    // Re-inserting moves it to the newest end.
    _waiting[item.id] = job;
    _changed();
    _pump();
    return job.done.future;
  }

  /// Drops a queued request that has not started. Returns whether there
  /// was one, so a caller knows the photo was never looked at.
  ///
  /// A video being scanned stops after the chunk in progress (issue
  /// #4675); what was scanned is kept, so this also returns true for it:
  /// it is asked for again, and resumes, when the diver comes back.
  bool cancelPending(String mediaId) {
    final job = _waiting.remove(mediaId);
    if (job != null) {
      // A video put back after it started carries on in the background.
      if (!_carryOnLeft(job)) job.done.complete();
      _changed();
      return true;
    }
    final running = _running;
    // A run's scan is the run's to stop (cancelRun), not the viewer's: a
    // diver swiping past a video the run is scanning must not cut it short
    // (issue #4727). Nor is a carried-on scan (issue #5334).
    if (running != null &&
        !running.fromRun &&
        !running.carryOn &&
        running.item.id == mediaId &&
        running.item.mediaType == MediaType.video &&
        !running.cancelled) {
      running.cancelled = true;
      return true;
    }
    return false;
  }

  /// The diver moved the playhead of the video [mediaId] to [positionMs]:
  /// a seek once it settled, or a pause when [seek] is false (issue #4709).
  /// A scan of that video follows it, now or when it starts; a report for
  /// a video not being scanned waits until it is, or until the diver
  /// leaves it ([forgetPlayhead]).
  ///
  /// A pause after a seek the scan has not followed yet keeps it a seek, so
  /// the move the seek asked for is not lost.
  void followPlayhead(String mediaId, int positionMs, {required bool seek}) {
    if (_disposed) return;
    final previous = _playheads[mediaId];
    final unfollowedSeek =
        previous != null &&
        previous.seek &&
        previous.sequence > (_followedPlayheads[mediaId] ?? 0);
    _playheads[mediaId] = PlayheadReport(
      ms: math.max(0, positionMs),
      seek: seek || unfollowedSeek,
      sequence: ++_playheadSequence,
    );
  }

  /// The diver left the video [mediaId]: its playhead report is dropped, so
  /// a later opening starts from the beginning. A page covering the viewer
  /// stops the scan ([cancelPending]) but keeps the report.
  void forgetPlayhead(String mediaId) {
    _playheads.remove(mediaId);
    _followedPlayheads.remove(mediaId);
  }

  /// The latest playhead report for the video [mediaId], or null.
  @visibleForTesting
  PlayheadReport? playheadOf(String mediaId) => _playheads[mediaId];

  bool isBusy(String mediaId) =>
      _running?.item.id == mediaId ||
      _waiting.containsKey(mediaId) ||
      _carryOnWaiting.containsKey(mediaId) ||
      _runWaiting.containsKey(mediaId);

  /// Whether the last scan asked for of the original of [mediaId] found that
  /// this device cannot decode it, and left the video as it was.
  bool originalUnreadable(String mediaId) =>
      _unreadableOriginals.contains(mediaId);

  /// How far the scan of the video [mediaId] has got, 0 to 1, while it is
  /// being scanned; null otherwise.
  double? progressOf(String mediaId) =>
      _running?.item.id == mediaId ? _videoProgress : null;

  /// Ticks whenever a request starts, finishes or is dropped.
  Stream<void> watchActivity() => _activity.stream;

  /// Records accepted and rejected decisions against the photo's current
  /// species tags. Nothing is written if another logbook opened while the
  /// rows and tags were being read. Runs after any dismissal of the same
  /// item already under way, never beside it.
  Future<void> reconcile(String mediaId) =>
      _decisionWrites.run(mediaId, () => _reconcile(mediaId));

  Future<void> _reconcile(String mediaId) async {
    final generation = _databaseGeneration();
    try {
      // Which animals a tag may accept follows the naming level. Only
      // decisions are written, so the level-applied flags stay in memory.
      final all = await identificationsAtLevel(
        _identifications,
        mediaId,
        await _namingLevel(),
        chosen: _chosenLevel?.call(),
      );
      if (all.isEmpty) return;
      final changed = reconcileDecisions(
        all,
        await _taggedSpecies(mediaId),
        now: _now().toUtc(),
      );
      if (changed.isNotEmpty && _databaseGeneration() == generation) {
        await _identifications.updateDecisions(changed);
        await _promoteNamed(mediaId, changed);
      }
    } on Object catch (e) {
      _log.debug('Could not reconcile identifications of $mediaId', error: e);
    }
  }

  /// The diver dismissed these suggestions; they come back only when the
  /// diver asks for the item to be analysed again (issue #4825). Never
  /// throws, and writes nothing if another logbook opened while it read.
  /// Runs after any reconcile of the same item already under way, so that
  /// one cannot write a decision over it from rows read before it.
  Future<void> reject(String mediaId, List<String> identificationIds) =>
      _decisionWrites.run(mediaId, () => _reject(mediaId, identificationIds));

  Future<void> _reject(String mediaId, List<String> identificationIds) async {
    final ids = identificationIds.toSet();
    final now = _now().toUtc();
    final generation = _databaseGeneration();
    try {
      final changed = [
        for (final i in await _identifications.forMedia(mediaId))
          if (ids.contains(i.id) &&
              i.decision != IdentificationDecision.rejected)
            i.copyWith(
              decision: IdentificationDecision.rejected,
              decidedAt: now,
            ),
      ];
      if (changed.isNotEmpty && _databaseGeneration() == generation) {
        await _identifications.updateDecisions(changed);
        await _promoteNamed(mediaId, changed);
      }
    } on Object catch (e) {
      _log.debug('Could not dismiss suggestions of $mediaId', error: e);
    }
  }

  /// The diver gave the animal [identificationId] on [mediaId] the species
  /// [speciesId] from the frame (issue #4675): held until its tag is
  /// written, when it is accepted as that species whatever the app's
  /// guess. Written at once, in both editing modes; never throws. In a
  /// logbook opened meanwhile the row is not there, so nothing is written.
  Future<void> claim(
    String mediaId,
    String identificationId,
    String speciesId,
  ) async {
    try {
      await _identifications.claim(identificationId, speciesId);
      // Named now: its crop syncs (issue #4876).
      await _crops.promote(mediaId, [identificationId]);
    } on Object catch (e) {
      _log.debug('Could not record the fish named on $mediaId', error: e);
    }
  }

  /// The diver changed a tag added in the open sitting from [fromSpeciesId]
  /// to [toSpeciesId] (issue #5884): the animals on [mediaId] claimed for
  /// the old species are claimed for the new one, written at once as the
  /// claim was. Runs after any reconcile of the same item under way. Never
  /// throws.
  Future<void> moveClaims(
    String mediaId,
    String fromSpeciesId,
    String toSpeciesId,
  ) => _decisionWrites.run(mediaId, () async {
    try {
      await _identifications.moveClaims(mediaId, fromSpeciesId, toSpeciesId);
    } on Object catch (e) {
      _log.debug('Could not move the claims on $mediaId', error: e);
    }
  });

  /// The diver said the animals accepted as [fromSpeciesId] on [mediaId]
  /// are [toSpeciesId] (issue #5854): they are claimed for it, to be
  /// accepted as it once its tag is written. Runs after any reconcile of
  /// the same item under way, as a dismissal does. Never throws.
  Future<void> reclaim(
    String mediaId,
    String fromSpeciesId,
    String toSpeciesId,
  ) => _decisionWrites.run(mediaId, () async {
    try {
      await _identifications.reclaim(mediaId, fromSpeciesId, toSpeciesId);
    } on Object catch (e) {
      _log.debug('Could not re-name the animals on $mediaId', error: e);
    }
  });

  /// For media deleted for good: drops their queued requests and waits for
  /// the one running, if it is one of them, so that what it found is
  /// written before the caller purges it rather than after.
  Future<void> settle(Iterable<String> mediaIds) async {
    final ids = mediaIds.toSet();
    _settling.addAll(ids);
    try {
      for (final id in ids) {
        _dropCarryOn(id);
        cancelPending(id);
        cancelRun(id);
      }
      while (_running != null && ids.contains(_running!.item.id)) {
        await _runningEnded;
      }
    } finally {
      _settling.removeAll(ids);
    }
  }

  /// Before every identification is cleared: drops every queued request
  /// and waits for the one running, stopping a video's scan after its
  /// chunk, so nothing is written back after the clear.
  Future<void> settleAll() => settle({
    ..._waiting.keys,
    ..._carryOnWaiting.keys,
    ..._runWaiting.keys,
    ?_running?.item.id,
  });

  /// Runs [change] (installing, updating or removing the pack) with no
  /// analysis under way: waits for the one running, holds queued requests,
  /// frees the models, runs [change], then forgets the cached pack and lets
  /// the queue go on. An analysis is never left using files [change]
  /// deletes, nor started on a pack half replaced. Changes run one after
  /// another (issue #5887): an install, a removal, a background adoption
  /// and the diver model's take each write the pack's folder, and none may
  /// run beside another. No change may call this itself.
  Future<T> changePack<T>(Future<T> Function() change) async {
    _paused++;
    final before = _changing;
    final mine = Completer<void>();
    _changing = mine.future;
    try {
      await before;
      while (_running != null) {
        await _runningEnded;
      }
      _pack = null;
      await _unloadModels();
      return await change();
    } finally {
      mine.complete();
      _pack = null;
      _paused--;
      _pump();
    }
  }

  /// The last pack change asked for, which the next waits out. It never
  /// fails: each change's own error goes to its caller.
  Future<void> _changing = Future<void>.value();

  /// The installed pack changed or was removed.
  Future<void> packChanged() => changePack(() async {});

  Future<void> dispose() async {
    _disposed = true;
    _holds?.removeListener(_onHoldsChanged);
    _holdQuietTimer?.cancel();
    _holdQuietTimer = null;
    _liveRelease?.call();
    _liveRelease = null;
    _idleTimer?.cancel();
    _upNext = null;
    _letGoAhead();
    for (final job in [
      ..._waiting.values,
      ..._carryOnWaiting.values,
      ..._runWaiting.values,
    ]) {
      job.outcome = RunItemOutcome.skipped;
      job.done.complete();
    }
    _waiting.clear();
    _carryOnWaiting.clear();
    _runWaiting.clear();
    await _runningEnded;
    await _unloadModels();
    await _activity.close();
  }

  /// Background scans held back go on once nothing has held them for
  /// [_holdQuiet].
  void _onHoldsChanged() {
    _holdQuietTimer?.cancel();
    _holdQuietTimer = null;
    if (_holds?.held ?? false) return;
    if (_holdQuiet <= Duration.zero) {
      _pump();
      return;
    }
    _holdQuietTimer = Timer(_holdQuiet, () {
      _holdQuietTimer = null;
      _pump();
    });
  }

  void _changed() {
    if (!_activity.isClosed) _activity.add(null);
  }

  /// Returns whether [job] should go back in the queue: a video stopped
  /// between chunks for other work.
  Future<bool> _process(_Job job) async {
    // Each step timed in the debug log (issue #5406).
    return SpeciesItemTiming.run(
      job.item.id,
      () => _processItem(job),
      outcome: () => job.outcome.name,
    );
  }

  Future<bool> _processItem(_Job job) async {
    final item = job.item;
    final generation = job.generation;
    // Asked for in a logbook since closed: the item is not this one's.
    if (_databaseGeneration() != generation) {
      job.outcome = RunItemOutcome.skipped;
      return false;
    }
    try {
      final video = item.mediaType == MediaType.video;
      if (!video && item.mediaType != MediaType.photo) {
        job.outcome = RunItemOutcome.skipped;
        return false;
      }
      if (video && !_videoRuns()) {
        job.outcome = RunItemOutcome.skipped;
        return false;
      }
      // Its original is on its way, or waiting to be scanned: nothing reads
      // the smaller copy meanwhile unless the diver picks it (issue #6158).
      if (video && !job.original && !job.asked && _originalDue(item.id)) {
        // Not looked at, so a run does not count it.
        job.outcome = RunItemOutcome.skipped;
        return false;
      }
      // A carried-on scan was started already, on opening or by hand: it
      // finishes whether or not media are identified on opening.
      if (!(job.fromRun || job.byHand || job.carryOn
          ? _runEnabled()
          : _enabled())) {
        job.outcome = RunItemOutcome.skipped;
        return false;
      }
      if (await _engine.availability() != VisionAvailability.available) {
        job.outcome = RunItemOutcome.failed;
        return false;
      }
      final pack = _pack ??= await _loadPack();
      if (pack == null) {
        // Stored names still count with no model installed (issue #4727).
        if (_databaseGeneration() != generation) return false;
        await reconcile(item.id);
        await _settled(job);
        return false;
      }
      final manifest = pack.pack.manifest;
      final cell = _regionCell(manifest, job.location);
      SpeciesItemTiming.current?.step('pack');

      final run = await _identifications.runFor(item.id);
      final madeHere = await _madeHere(run);
      final stored = await _withoutLeftovers(
        item.id,
        run,
        await _identifications.forMedia(item.id),
        madeHere: madeHere,
        generation: generation,
      );
      // A video's fish kept unnamed at a stop have no crop or embedding
      // yet: the resumed scan names them.
      final named = [
        for (final i in stored)
          if (!i.isPending) i,
      ];
      final undecided = [
        for (final i in named)
          if (i.decision == IdentificationDecision.undecided) i,
      ];
      final cropsPresent = await _cropsPresent(
        _crops,
        item.id,
        named,
        tags: item.isVideo ? await _taggedSpecies(item.id) : const [],
      );
      // A video's tracks are named again only when their pack or place
      // changed: its embeddings are not read otherwise.
      final namesCurrent =
          video &&
          run != null &&
          run.packVersion == manifest.packVersion &&
          run.locationCell == cell;
      final storedEmbeddings = run == null || namesCurrent
          ? const <String, Float32List>{}
          : await _embeddings.get([
              for (final i in undecided) i.id,
            ], classifierId: manifest.classifier.embeddingId);
      final embeddingsPresent =
          namesCurrent || storedEmbeddings.length == undecided.length;
      SpeciesItemTiming.current?.step('prepare');
      var putBack = false;
      if (video) {
        final release = _holdVideo(item);
        try {
          putBack = await _refreshVideo(
            job,
            pack,
            run,
            stored,
            undecided,
            storedEmbeddings,
            cell: cell,
            cropsPresent: cropsPresent,
            embeddingsPresent: embeddingsPresent,
            madeHere: madeHere,
            generation: generation,
          );
        } finally {
          release?.call();
        }
      } else {
        final action = job.fresh
            ? RefreshAction.analyse
            : decideRefresh(
                run: run,
                packVersion: manifest.packVersion,
                detectorId: _runDetectorId(manifest, video: false),
                classifierId: manifest.classifier.embeddingId,
                cell: cell,
                cropsPresent: cropsPresent,
                embeddingsPresent: embeddingsPresent,
                madeHere: madeHere,
              );
        switch (action) {
          case RefreshAction.none:
            break;
          case RefreshAction.rename:
            await _rename(
              pack,
              run!,
              undecided,
              storedEmbeddings,
              cell,
              generation,
            );
          case RefreshAction.analyse:
            await _analyse(pack, job, stored, cell, generation);
            job.freshStarted();
        }
        // An analysis stored its own diver check from the same pass.
        if (action != RefreshAction.analyse) {
          await _checkDivers(job, pack, generation);
        }
      }
      if (_databaseGeneration() != generation) return false;
      await reconcile(item.id);
      SpeciesItemTiming.current?.step('reconcile');
      await _settled(job);
      SpeciesItemTiming.current?.step('settled');
      return putBack;
    } on Object catch (e) {
      _log.debug('Could not identify marine life in ${item.id}', error: e);
      job.outcome = runOutcomeOf(e);
      return false;
    }
  }

  Future<void> _analyse(
    LoadedPack pack,
    _Job job,
    List<MediaIdentification> storedBefore,
    int? cell,
    int generation,
  ) async {
    var stored = storedBefore;
    final item = job.item;
    final ahead = await _takeAhead(job);
    final image =
        ahead?.image ?? await (job.resolveImage ?? _resolveImage)(item);
    SpeciesItemTiming.current?.step(ahead == null ? 'resolve' : 'ahead');
    if (image == null) {
      job.outcome = RunItemOutcome.unreadable;
      return;
    }
    // Another logbook opened while the photo was read: not worth analysing.
    if (_databaseGeneration() != generation) {
      job.outcome = RunItemOutcome.skipped;
      return;
    }
    final VisionAnalysis analysis;
    try {
      analysis = await _analyseImage(
        pack,
        image,
        ticket: ahead?.ticket,
        asked: () => _startAhead(job, pack),
      );
    } finally {
      _armIdleUnload();
    }
    SpeciesItemTiming.current?.step('analyse');
    _notePeopleOff(analysis.peopleFailure);
    // The diver check rides along and never costs the fish: one that
    // cannot be stored leaves the photo to be checked when next opened.
    try {
      await _storeDiverCheck(item.id, pack, analysis.people, generation);
    } on Object catch (e) {
      _log.debug('Could not store the diver check of ${item.id}', error: e);
    }
    final results = await nameCrops(pack, [
      for (final d in analysis.detections)
        (
          embedding: d.embedding,
          shorterSide: d.pixelWidth < d.pixelHeight
              ? d.pixelWidth
              : d.pixelHeight,
        ),
    ], cell);
    SpeciesItemTiming.current?.step('name');
    final now = _now().toUtc();
    final fresh = <MediaIdentification>[];
    final byId = <String, VisionDetection>{};
    for (var k = 0; k < analysis.detections.length; k++) {
      final d = analysis.detections[k];
      final id = _newId();
      byId[id] = d;
      fresh.add(
        _named(
          MediaIdentification(
            id: id,
            mediaId: item.id,
            box: IdentificationBox(
              x: d.x,
              y: d.y,
              width: d.width,
              height: d.height,
            ),
            boxPixelWidth: d.pixelWidth,
            boxPixelHeight: d.pixelHeight,
            detectorScore: d.score,
            openScore: 0,
            candidates: const [],
            locationLimited: false,
            suggestable: false,
            decision: IdentificationDecision.undecided,
            createdAt: now,
          ),
          results[k],
          pack.pack.manifest.naming,
        ),
      );
    }
    // Dismissals come back only for a photo that was looked at again: an
    // analysis or naming that failed leaves them as they were.
    if (job.fresh) {
      final reopened = await _reopen(job, stored);
      if (reopened == null) return;
      stored = reopened;
    }
    final manifest = pack.pack.manifest;
    final analysedBy = await _deviceId();
    late final ({
      List<MediaIdentification> keep,
      List<MediaIdentification> insert,
      List<String> deleteIds,
    })
    carried;
    // What the diver said is carried as it is stored when the run is
    // written, read in the same transaction: a pill dismissed while the
    // photo was being analysed stays dismissed (issue #5165).
    final wrote = await _identifications.storeRunAfterReading(
      item.id,
      read: stored.isNotEmpty,
      build: (current) async {
        final asStored = {for (final i in current ?? stored) i.id: i};
        carried = carryDecisions(
          previous: [for (final i in stored) ?asStored[i.id]],
          fresh: fresh,
        );
        if (_databaseGeneration() != generation) return null;
        return (
          run: MediaIdentificationRun(
            mediaId: item.id,
            packVersion: manifest.packVersion,
            detectorId: manifest.detectorSetId,
            classifierId: manifest.classifier.embeddingId,
            locationCell: cell,
            analysedAt: now,
            imageWidth: analysis.imageWidth,
            imageHeight: analysis.imageHeight,
            detectionCount: carried.keep.length + carried.insert.length,
            analysedBy: analysedBy,
            runId: _newRunId(),
            namingBars: NamingBars.fromNaming(manifest.naming),
          ),
          insert: carried.insert,
          deleteIds: carried.deleteIds,
        );
      },
    );
    if (!wrote) return;
    SpeciesItemTiming.current?.step('storeRun');
    // Rows first: a crop or embedding that fails to write leaves a row the
    // next opening sees as incomplete, and analyses again.
    await _embeddings.delete(carried.deleteIds);
    await _crops.delete(item.id, carried.deleteIds);
    await _embeddings.put({
      for (final i in carried.insert) i.id: byId[i.id]!.embedding,
    }, classifierId: manifest.classifier.embeddingId);
    SpeciesItemTiming.current?.step('embeddings');
    for (final i in carried.insert) {
      await _crops.write(
        item.id,
        i.id,
        byId[i.id]!.cropJpeg,
        named: isNamed(i),
      );
    }
    await _crops.markAnalysed(item.id);
    SpeciesItemTiming.current?.step('crops(${carried.insert.length})');
  }

  /// Runs the models over [image]. Models the system unloaded behind the
  /// service's back (an iOS memory warning) are loaded again, once.
  /// [ticket] is the one [image] was prepared under, if it was; [asked] is
  /// called as soon as the engine is asked for it.
  Future<VisionAnalysis> _analyseImage(
    LoadedPack pack,
    IdentificationImage image, {
    int? ticket,
    void Function()? asked,
  }) async {
    Future<VisionAnalysis> attempt() async {
      await _ensureLoaded(pack);
      final reply = _askEngine(image, ticket);
      asked?.call();
      final analysis = await reply;
      _memoryReadout?.recordLater(() => 'photo');
      return analysis;
    }

    try {
      return await attempt();
    } on VisionEngineException catch (e) {
      if (e.code != VisionEngineException.notLoaded) rethrow;
      _loadedModels = null;
      return attempt();
    }
  }

  /// How many live namers hold the models loaded.
  int _liveHolds = 0;

  /// Names what a camera sees (issue #5122): the frame's animals and, for
  /// each, the suggested candidate or null. The candidate rather than its
  /// English name, so the overlay can show the diver's language (#656).
  /// Nothing is stored. No location limits the names: a camera may be
  /// pointed at an aquarium.
  ///
  /// Holds the models loaded until [releaseLiveNaming]. Null when the
  /// feature is off, no model can run here, or no pack is installed.
  Future<LiveNaming?> liveNaming() async {
    if (!_runEnabled() || _disposed) return null;
    if (await _engine.availability() != VisionAvailability.available) {
      return null;
    }
    final pack = _pack ??= await _loadPack();
    if (pack == null) return null;
    await _ensureLoaded(pack);
    if (_liveHolds++ == 0) _liveRelease = _holds?.hold();
    _idleTimer?.cancel();
    return (
      // Through the same reload-once as a photo: the models can be unloaded
      // behind this hold (another service on the engine, a memory warning).
      analyze: (Uint8List jpeg) =>
          _analyseImage(pack, IdentificationImage.bytes(jpeg)),
      name: (List<VisionDetection> found) async {
        final results = await nameCrops(pack, [
          for (final f in found)
            (
              embedding: f.embedding,
              shorterSide: math.min(f.pixelWidth, f.pixelHeight),
            ),
        ], null);
        return [
          for (final r in results)
            r.suggestable && r.candidates.isNotEmpty
                ? r.candidates.first.candidate
                : null,
        ];
      },
    );
  }

  /// The installed pack, loaded once and kept while this service keeps it.
  /// The Identify viewer's own service reads it here rather than load a
  /// second copy (issue #5122). Null with no pack installed.
  Future<LoadedPack?> loadedPack() async {
    final pack = _pack ??= await _loadPack();
    // Let go of after the usual quiet spell, as a pack used here would be.
    if (!_disposed) _armIdleUnload();
    return pack;
  }

  /// Lets go of a [liveNaming] hold; the models are freed after the usual
  /// quiet spell once no hold is left.
  void releaseLiveNaming() {
    if (_liveHolds == 0) return;
    _liveHolds--;
    if (_liveHolds > 0) return;
    _liveRelease?.call();
    _liveRelease = null;
    if (!_disposed) _armIdleUnload();
  }

  Future<void> _ensureLoaded(LoadedPack pack) async {
    // The limit is read at every load check, so a new one is loaded before
    // the next photo or frame is looked at.
    final limit = _boxLimit();
    // The people detector runs only behind its flag (issue #5887).
    final people = diverDetectionEnabled ? pack.pack.peopleDetectorPath : null;
    final key =
        '${pack.pack.directory}|${pack.pack.manifest.packVersion}|'
        '${limit ?? ''}|${people ?? ''}';
    if (_loadedModels == key && _engineHolds[_engine] == key) return;
    // Unknown until the load ends, which may leave the engine empty.
    _engineHolds[_engine] = null;
    await _engine.load(
      VisionModels.fromManifest(
        pack.pack.manifest,
        detectorPaths: pack.pack.detectorPaths,
        classifierPath: pack.pack.classifierPath,
        peopleDetectorPath: people,
      ).withBoxLimit(limit),
    );
    _loadedModels = key;
    _engineHolds[_engine] = key;
    _loads++;
    _memoryReadout?.recordLater(() => 'load');
  }

  /// After a quiet spell the models and the pack's tables are freed. A
  /// spell that ends while a photo is being looked at waits for another.
  void _armIdleUnload() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleUnload, () {
      if (_disposed) return;
      if (_running != null || _waiting.isNotEmpty || _liveHolds > 0) {
        _armIdleUnload();
        return;
      }
      _pack = null;
      unawaited(_unloadModels());
    });
  }

  Future<void> _unloadModels() async {
    _idleTimer?.cancel();
    if (_loadedModels == null) return;
    _loadedModels = null;
    _engineHolds[_engine] = null;
    try {
      await _engine.unload();
      _memoryReadout?.recordLater(() => 'unload');
    } on Object catch (e) {
      _log.debug('Could not unload the marine life models', error: e);
    }
  }
}
