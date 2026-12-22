import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/core/services/media_store/offline_copies_policies.dart';
import 'package:submersion/core/services/media_store/resumable_download.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/offline_copies_limit_plan.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';

part 'offline_copies_keeper_removal.dart';
part 'offline_copies_keeper_rules.dart';

/// The store this device reads, when it has a usable one.
typedef KeeperRuntime = ({
  MediaObjectStore store,
  String storeId,
  MediaCacheStore? cache,
});

const _gib = 1024 * 1024 * 1024;
const _thumbSuffix = '.thumb';

/// Keeps a copy of every store-backed photo and video the diver chose on this
/// device, so they open with no connection (issue #5443).
///
/// A reconcile loop, not a queue: each pass compares what the library wants
/// kept with what is kept, downloads what is missing one item at a time,
/// newest first, and removes what is no longer wanted. Runs only while the
/// app does; a download cut short leaves a partial file that the next pass
/// resumes.
class OfflineCopiesKeeper {
  OfflineCopiesKeeper({
    required OfflineCopyCandidates candidates,
    required KeptCopyStore kept,
    required KeptCopyFailuresRepository failures,
    required OfflineCopiesPolicies policies,
    required NetworkStatusService network,
    required DeviceStorageService storage,
    required Future<KeeperRuntime?> Function() runtime,
    required Future<String> Function() deviceId,
    SharedPreferences? prefs,
    Clock clock = const Clock(),
    Duration runtimeTimeout = const Duration(seconds: 60),
    Duration previewTimeout = const Duration(seconds: 5),
    int posterAllowance = 1024 * 1024,
  }) : _candidates = candidates,
       _kept = kept,
       _failures = failures,
       _policies = policies,
       _network = network,
       _storage = storage,
       _runtime = runtime,
       _deviceId = deviceId,
       _prefs = prefs,
       _clock = clock,
       _runtimeTimeout = runtimeTimeout,
       _previewTimeout = previewTimeout,
       _posterAllowance = posterAllowance;

  final OfflineCopyCandidates _candidates;
  final KeptCopyStore _kept;
  final KeptCopyFailuresRepository _failures;
  final OfflineCopiesPolicies _policies;
  final NetworkStatusService _network;
  final DeviceStorageService _storage;
  final Future<KeeperRuntime?> Function() _runtime;
  final Future<String> Function() _deviceId;
  final SharedPreferences? _prefs;
  final Clock _clock;

  /// How long a pass waits for the store runtime before it reads as no
  /// store. A runtime stuck loading would otherwise hold the single pass,
  /// and every later one, for the rest of the session.
  final Duration _runtimeTimeout;

  /// How long the page's limit preview waits for the store runtime before
  /// it walks the kept copies alone: the diver is waiting on Save.
  final Duration _previewTimeout;

  /// The room the storage limit keeps for a poster still to download beside
  /// its copy: a poster is a small JPEG, well under this. Counting it before
  /// the download as after keeps the item at the limit's edge from being
  /// fetched on one pass and removed on the next.
  final int _posterAllowance;

  /// Thumbnails the store did not have this session, so a missing poster is
  /// asked for once, not on every pass.
  /// Keyed by hash, valued by the store and thumbnail upload the miss was
  /// for: a new upload, or another store, is asked again.
  final _thumbMisses = <String, String>{};

  /// Sizes the store answered this session, by object key and upload: the
  /// storage limit's walk asks for an unsized item on every pass otherwise.
  final _storeSizes = <String, int>{};

  static const lastSweepKey = 'media_keep_last_sweep';
  static const _progressEvery = Duration(milliseconds: 250);

  final _log = LoggerService.forClass(
    OfflineCopiesKeeper,
    category: LogCategory.media,
  );
  final _status = StreamController<OfflineCopiesStatus>.broadcast();
  OfflineCopiesStatus _current = const OfflineCopiesStatus();
  Future<void>? _running;
  bool _again = false;
  bool _cancel = false;

  /// Bytes the next download may add before the kept volume reaches its
  /// floor, when its size is unknown so [_gate] could not check it; and
  /// whether the download under way went past them.
  int? _budget;
  bool _overBudget = false;
  bool _disposed = false;
  DateTime? _lastProgressAt;
  Timer? _retryTimer;
  DateTime? _scheduledRetryAt;

  /// Removals under way: while one runs no pass starts, and one asked for
  /// meanwhile ([_afterRemoval]) runs once it ends.
  int _removals = 0;
  bool _afterRemoval = false;

  /// When a failed download is next tried, if one waits on a time. Nothing
  /// else wakes the keeper when a backoff ends, so it sets its own timer.
  DateTime? get scheduledRetryAt => _scheduledRetryAt;

  Stream<OfflineCopiesStatus> get status => _status.stream;
  OfflineCopiesStatus get current => _current;

  void _emit(OfflineCopiesStatus status) {
    _current = status;
    if (!_status.isClosed) _status.add(status);
  }

  /// Runs a pass, or, while one runs, asks for exactly one more after it.
  Future<void> reconcile() {
    if (_disposed) return Future.value();
    if (_removals > 0) {
      _afterRemoval = true;
      return Future.value();
    }
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      try {
        await _pass();
      } on Object catch (e, stack) {
        _log.warning('Offline copies pass failed', error: e, stackTrace: stack);
        _emit(_current.copyWith(running: false, clearCurrent: true));
      }
    } while (_again && !_disposed && _removals == 0);
    if (_again && _removals > 0) _afterRemoval = true;
  }

  /// Stops the download under way at its next chunk.
  void cancelCurrent() => _cancel = true;

  Future<bool> _wants(MediaType type) async => switch (type) {
    MediaType.video => await _policies.keepVideos(),
    MediaType.photo => await _policies.keepPhotos(),
    _ => false,
  };

  Future<void> _pass() async {
    final videos = await _policies.keepVideos();
    final photos = await _policies.keepPhotos();
    if (!videos && !photos) {
      _emit(const OfflineCopiesStatus(hold: KeeperHold.off));
      return;
    }
    _retryTimer?.cancel();
    _scheduledRetryAt = null;
    KeeperRuntime? runtime;
    try {
      // Re-typed first: a runtime future typed non-nullable (a closure that
      // never returns null) would reject the null [onTimeout] gives.
      runtime = await _runtime()
          .then<KeeperRuntime?>((runtime) => runtime)
          .timeout(_runtimeTimeout, onTimeout: () => null);
    } on Object catch (e) {
      // A runtime that failed to build (credentials expired, an account
      // gone) is no store here, and the page says so.
      _log.info('No media store for offline copies', error: e);
      runtime = null;
    }
    if (runtime == null) {
      // No store, no reconcile: nothing is fetched and nothing is removed.
      // A store that is only unreachable for now (credentials locked, an
      // account being reconnected, a library mid-restore) must not cost the
      // diver a copy.
      _emit(const OfflineCopiesStatus(hold: KeeperHold.noStore));
      return;
    }
    _emit(const OfflineCopiesStatus(running: true));
    final deviceId = await _deviceId();
    final wanted = await _candidates.wanted(
      videos: videos,
      photos: photos,
      storeId: runtime.storeId,
      deviceId: deviceId,
    );
    final versions = await _kept.keptVersions();
    final thumbs = await _kept.keptThumbVersions();
    // The storage limit, when one is set: only the newest that fit stay.
    final limit = await _policies.limitBytes();
    final ranked = limit == null
        ? null
        : await _candidates.keepableNewestFirst(
            videos: videos,
            photos: photos,
            deviceId: deviceId,
          );
    final plan = limit == null
        ? null
        : await _planLimit(
            limit,
            ranked!,
            wanted,
            versions,
            store: runtime.store,
          );
    if (plan != null) {
      _emit(
        OfflineCopiesStatus(
          running: true,
          limitReached: plan.reached,
          keptBackTo: plan.keptBackTo,
          outsideLimit: plan.outside,
          tooLarge: plan.tooLarge,
        ),
      );
    }
    bool inLimit(KeepCandidate c) =>
        plan == null || plan.within.contains(c.contentHash);
    final toFetch = [
      for (final c in wanted)
        if (inLimit(c) &&
            !(plan?.keepAsIs.contains(c.contentHash) ?? false) &&
            _needsFetch(c, versions))
          c,
    ];
    var hold = KeeperHold.none;
    int? freeBytes;
    for (final candidate in toFetch) {
      if (_disposed || _again || _removals > 0) break;
      if (!await _wants(candidate.type)) continue;
      if (!await _failures.isDue(candidate)) continue;
      // A copy already in the media cache needs no network and no room.
      if (await _promote(runtime, candidate)) {
        if (candidate.hasThumb &&
            !_thumbCurrent(candidate, thumbs) &&
            await _keepThumb(
              runtime,
              candidate,
              fromStore: await _networkAllows(),
              replacing: thumbs.containsKey(candidate.contentHash),
            )) {
          thumbs[candidate.contentHash] = candidate.thumbStamp;
        }
        continue;
      }
      final gate = await _gate(runtime.store, candidate);
      if (gate != null) {
        hold = gate.hold;
        freeBytes = gate.free;
        break;
      }
      final outcome = await _keep(runtime, candidate);
      if (outcome == _Outcome.kept &&
          candidate.hasThumb &&
          !_thumbCurrent(candidate, thumbs)) {
        if (await _keepThumb(
          runtime,
          candidate,
          fromStore: true,
          replacing: thumbs.containsKey(candidate.contentHash),
        )) {
          thumbs[candidate.contentHash] = candidate.thumbStamp;
        }
      }
      if (outcome == _Outcome.lowStorage) {
        hold = KeeperHold.lowStorage;
        freeBytes = (await _storage.space(_kept.root.path))?.free;
        break;
      }
      if (outcome == _Outcome.cancelled) {
        _again = true;
        break;
      }
    }
    if (!_again) {
      // Posters of copies already kept: from the media cache always, from
      // the store only when the network allows.
      final fromStore = hold == KeeperHold.none && await _networkAllows();
      for (final candidate in wanted) {
        if (_disposed || _again || _removals > 0) break;
        final hash = candidate.contentHash;
        if (!candidate.hasThumb ||
            !inLimit(candidate) ||
            _thumbCurrent(candidate, thumbs) ||
            _thumbMisses[hash] == _thumbVersion(runtime, candidate) ||
            !versions.containsKey(hash)) {
          continue;
        }
        await _keepThumb(
          runtime,
          candidate,
          fromStore: fromStore,
          replacing: thumbs.containsKey(hash),
        );
      }
    }
    await _tail(
      wanted,
      keepable: ranked != null
          ? {for (final item in ranked) item.hash}
          : await _candidates.keepable(
              videos: videos,
              photos: photos,
              deviceId: deviceId,
            ),
      // Past an unknown size nothing is removed: a wrong size must never
      // cost a copy.
      limitKeeps: plan != null && plan.complete ? plan.within : null,
      keepAsIs: plan?.keepAsIs ?? const {},
    );
    await _scheduleRetry({for (final c in wanted) c.contentHash});
    _emit(
      OfflineCopiesStatus(
        hold: hold,
        freeBytes: freeBytes,
        running: false,
        limitReached: plan?.reached ?? false,
        keptBackTo: plan?.keptBackTo,
        outsideLimit: plan?.outside ?? 0,
        tooLarge: plan?.tooLarge ?? 0,
      ),
    );
  }

  /// The storage limit's walk. The store is asked a size only when the
  /// network lets the keeper download, never over mobile data the diver has
  /// not allowed; [store] null asks nothing.
  Future<OfflineCopiesLimitPlan> _planLimit(
    int limit,
    List<({String hash, DateTime at})> ranked,
    List<KeepCandidate> wanted,
    Map<String, int?> versions, {
    required MediaObjectStore? store,
    bool unknownAsNone = false,
  }) async {
    final mayAsk = store != null && await _networkAllows();
    return planOfflineCopiesLimit(
      limit: limit,
      ranked: ranked,
      wanted: wanted,
      keptSizes: await _kept.sizes(),
      keptThumbSizes: await _kept.thumbSizes(),
      keptCopies: versions.keys.toSet(),
      needsFetch: (c) => _needsFetch(c, versions),
      sizeOf: (c) async => mayAsk ? _sizeOf(store, c) : null,
      posterAllowance: _posterAllowance,
      takesNoRoom: await _failures.waitingForRetry(wanted),
      unknownAsNone: unknownAsNone,
    );
  }

  /// The kept copies, and their bytes, that a storage limit of [limit]
  /// would remove, for the page to ask before lowering it. Newer items not
  /// downloaded yet count against it, as they will in the pass. An unknown
  /// size counts as none and a store that does not answer is left out, so
  /// this is a lower bound: whatever the pass removes later, the diver was
  /// asked first whenever a kept copy goes.
  Future<({int count, int bytes})> previewLimit(int limit) async {
    final videos = await _policies.keepVideos();
    final photos = await _policies.keepPhotos();
    if (!videos && !photos) return (count: 0, bytes: 0);
    KeeperRuntime? runtime;
    try {
      runtime = await _runtime()
          .then<KeeperRuntime?>((runtime) => runtime)
          .timeout(_previewTimeout, onTimeout: () => null);
    } on Object {
      runtime = null;
    }
    final deviceId = await _deviceId();
    final ranked = await _candidates.keepableNewestFirst(
      videos: videos,
      photos: photos,
      deviceId: deviceId,
    );
    final versions = await _kept.keptVersions();
    final plan = await _planLimit(
      limit,
      ranked,
      runtime == null
          ? const []
          : await _candidates.wanted(
              videos: videos,
              photos: photos,
              storeId: runtime.storeId,
              deviceId: deviceId,
            ),
      versions,
      store: runtime?.store,
      unknownAsNone: true,
    );
    return copiesOutsideLimit(
      plan,
      ranked: ranked,
      keptCopies: versions.keys.toSet(),
      keptSizes: await _kept.sizes(),
    );
  }

  /// Whether the network lets the keeper download now.
  Future<bool> _networkAllows() async => switch (await _network.current()) {
    NetworkKind.offline => false,
    NetworkKind.cellular => await _policies.useCellular(),
    NetworkKind.unmetered => true,
  };

  /// The first gate [candidate] fails, or null when it may be fetched.
  Future<({KeeperHold hold, int? free})?> _gate(
    MediaObjectStore store,
    KeepCandidate candidate,
  ) async {
    switch (await _network.current()) {
      case NetworkKind.offline:
        return (hold: KeeperHold.offline, free: null);
      case NetworkKind.cellular:
        if (!await _policies.useCellular()) {
          return (hold: KeeperHold.waitingForWifi, free: null);
        }
      case NetworkKind.unmetered:
        break;
    }
    _budget = null;
    final space = await _storage.space(_kept.root.path);
    if (space == null) return null;
    final floor = _floorOf(space.total);
    // The row's record first: a HEAD per item only when it has none.
    final size = candidate.sizeBytes ?? await _sizeOf(store, candidate);
    // An unknown size is checked as it downloads instead.
    if (size == null) _budget = space.free - floor;
    final partial = await _kept.partialFile(_partialName(candidate));
    final held = await partial.exists() ? await partial.length() : 0;
    final needed = max(0, (size ?? 0) - held);
    if (space.free - needed < floor) {
      return (hold: KeeperHold.lowStorage, free: space.free);
    }
    return null;
  }

  /// Whether [bytes] more would leave the kept volume above its floor; a
  /// volume that cannot say has room.
  Future<bool> _roomFor(int bytes) async {
    final space = await _storage.space(_kept.root.path);
    return space == null || space.free - bytes >= _floorOf(space.total);
  }

  /// The object's size, or null when the store cannot say. A failure here
  /// is left for the download to meet and record.
  Future<int?> _sizeOf(MediaObjectStore store, KeepCandidate c) async {
    final key = '${_objectKey(c)}|${c.stamps}';
    final known = _storeSizes[key];
    if (known != null) return known;
    try {
      final size = (await store.head(_objectKey(c)))?.sizeBytes;
      if (size != null) _storeSizes[key] = size;
      return size;
    } on Object {
      return null;
    }
  }

  /// Moves [c]'s copy in the media cache into the pool. True when it did.
  Future<bool> _promote(KeeperRuntime runtime, KeepCandidate c) async {
    final cache = runtime.cache;
    if (cache == null) return false;
    final promoted = await _kept.promoteFrom(
      cache,
      c.contentHash,
      rendition: c.rendition,
      sourceVersion: c.rendition ? c.storeStamp?.millisecondsSinceEpoch : null,
      extension: _keptExtension(c),
    );
    if (promoted) await _failures.clear(c.contentHash);
    return promoted;
  }

  Future<_Outcome> _keep(KeeperRuntime runtime, KeepCandidate c) async {
    final hash = c.contentHash;
    final version = c.rendition ? c.storeStamp?.millisecondsSinceEpoch : null;
    final extension = _keptExtension(c);
    _cancel = false;
    _overBudget = false;
    final name = c.originalFilename ?? hash;
    _lastProgressAt = null;
    _emit(
      OfflineCopiesStatus(
        running: true,
        currentName: name,
        currentBytes: 0,
        limitReached: _current.limitReached,
        keptBackTo: _current.keptBackTo,
        outsideLimit: _current.outsideLimit,
        tooLarge: _current.tooLarge,
      ),
    );
    final partialName = _partialName(c);
    final partial = await _kept.partialFile(partialName);
    if (c.rendition) await _dropReplacedPartial(runtime.store, c, partial);
    final held = await _lengthOf(partial);
    try {
      await _download(runtime.store, _objectKey(c), partial, held: held);
      if (!c.rendition &&
          (await sha256OfFile(partial)).hash.toLowerCase() !=
              hash.toLowerCase()) {
        await _kept.discardPartial(partialName);
        // Bytes resumed from an earlier partial are the likeliest culprit,
        // and the partial is gone now: one more download from zero, with
        // backoff, before it waits for the diver.
        await _failures.record(
          c,
          held > 0
              ? KeptCopyErrorKind.transient
              : KeptCopyErrorKind.hashMismatch,
          'downloaded bytes do not match',
        );
        return _Outcome.failed;
      }
      if (!await _wants(c.type)) {
        await _kept.discardPartial(partialName);
        return _Outcome.cancelled;
      }
      await _kept.put(
        hash,
        partial,
        thumb: false,
        extension: extension,
        sourceVersion: version,
      );
      // A switch turned off (and its copies removed) while the copy was
      // being put leaves nothing behind.
      if (!await _wants(c.type)) {
        await _kept.remove(hash);
        return _Outcome.cancelled;
      }
      await _failures.clear(hash);
      return _Outcome.kept;
    } on DownloadCancelled {
      // Past the floor: the partial stays to resume once there is room.
      if (_overBudget) return _Outcome.lowStorage;
      if (!await _wants(c.type)) await _kept.discardPartial(partialName);
      return _Outcome.cancelled;
    } on Object catch (e) {
      if (_isNoSpace(e)) return _Outcome.lowStorage;
      final notFound =
          e is MediaStoreException && e.kind == MediaStoreErrorKind.notFound;
      if (notFound) {
        await _kept.discardPartial(partialName);
      } else if (await _lengthOf(partial) > held) {
        // Cut short after progress (the app sent to the background, a
        // dropped connection): not a failure, so no backoff. The pass runs
        // again and resumes from the partial at once; an attempt that gets
        // nowhere is recorded as usual.
        _again = true;
        return _Outcome.failed;
      }
      await _failures.record(
        c,
        notFound ? KeptCopyErrorKind.notFound : KeptCopyErrorKind.transient,
        e.toString(),
      );
      return _Outcome.failed;
    } finally {
      _emit(_current.copyWith(clearCurrent: true));
    }
  }

  /// Discards [c]'s partial rendition when the store has replaced the object
  /// since the partial was last written. Every version of a rendition shares
  /// one key, and renditions carry no hash to check, so resuming would
  /// splice two encodes into a file that will not play. A store that cannot
  /// say leaves the partial as it is.
  Future<void> _dropReplacedPartial(
    MediaObjectStore store,
    KeepCandidate c,
    File partial,
  ) async {
    try {
      if (await _lengthOf(partial) == 0) return;
      final info = await store.head(_objectKey(c));
      if (info != null &&
          info.lastModified.isAfter(await partial.lastModified())) {
        await _kept.discardPartial(_partialName(c));
      }
    } on Object catch (e) {
      _log.info('Could not check the partial of ${c.contentHash}', error: e);
    }
  }

  Future<void> _download(
    MediaObjectStore store,
    String key,
    File partial, {
    required int held,
  }) {
    final budget = _budget;
    void progress(int done, int? total) {
      if (budget != null && done - held > budget) _overBudget = true;
      final now = _clock.now();
      final last = _lastProgressAt;
      if (last != null &&
          now.difference(last) < _progressEvery &&
          (total == null || done < total)) {
        return;
      }
      _lastProgressAt = now;
      _emit(_current.copyWith(currentBytes: done, currentTotal: total));
    }

    if (store is ResumableDownloadStore) {
      return (store as ResumableDownloadStore).getFileFrom(
        key,
        partial,
        onProgress: progress,
        isCancelled: () => _cancel || _overBudget || _disposed || _removals > 0,
      );
    }
    // A store that cannot resume (iCloud) starts over.
    if (_cancel || _disposed || _removals > 0) {
      throw const DownloadCancelled();
    }
    return store.getFile(key, partial, onProgress: progress);
  }

  /// Fetches [c]'s thumbnail into the pool: from the media cache when it is
  /// there, else from the store when [fromStore] allows. Best-effort: a
  /// missing thumb fails nothing. True when it is kept.
  ///
  /// [replacing] a poster uploaded again skips the media cache, whose poster
  /// carries no version and may be the old one.
  Future<bool> _keepThumb(
    KeeperRuntime runtime,
    KeepCandidate c, {
    required bool fromStore,
    bool replacing = false,
  }) async {
    final hash = c.contentHash;
    // [c] was wanted when the pass began; its switch may be off by now.
    if (!await _wants(c.type)) return false;
    final cached = replacing ? null : await runtime.cache?.peekThumb(hash);
    if (cached == null && !fromStore) return false;
    final temp = await _kept.partialFile('$hash$_thumbSuffix');
    try {
      if (cached != null) {
        await cached.copy(temp.path);
      } else {
        await runtime.store.getFile(StoreKeys.thumbKey(hash), temp);
      }
      // A poster is small, but the floor holds for it as for any copy.
      if (!await _wants(c.type) || !await _roomFor(await temp.length())) {
        await _kept.discardPartial('$hash$_thumbSuffix');
        return false;
      }
      await _kept.put(hash, temp, thumb: true, sourceVersion: c.thumbStamp);
      return true;
    } on Object catch (e) {
      _log.info('No offline thumbnail for $hash', error: e);
      // Only a thumbnail the store does not have is left alone; a network or
      // account failure is tried again on a later pass.
      if (e is MediaStoreException && e.kind == MediaStoreErrorKind.notFound) {
        _thumbMisses[hash] = _thumbVersion(runtime, c);
      }
      await _kept.discardPartial('$hash$_thumbSuffix');
      return false;
    }
  }

  /// Removes what is no longer wanted: kept copies no row of a kept type
  /// names any more (or that became local), failures and partials of items
  /// no longer wanted. A copy whose row another store stamped stays.
  ///
  /// With [limitKeeps] (a storage limit whose walk knew every size), copies
  /// and partials outside it go too: the oldest make room for the newest.
  Future<void> _tail(
    List<KeepCandidate> wanted, {
    required Set<String> keepable,
    Set<String>? limitKeeps,
    Set<String> keepAsIs = const {},
  }) async {
    bool stays(String hash) =>
        keepable.contains(hash) &&
        (limitKeeps == null || limitKeeps.contains(hash));
    final hashes = {for (final c in wanted) c.contentHash};
    for (final hash in await _everyKeptHash()) {
      if (!stays(hash)) await _kept.remove(hash);
    }
    await _failures.keepOnly(hashes);
    // A partial of an object no longer wanted, or of another variant of a
    // wanted one (a rendition since replaced, or upgraded to the original),
    // can never be resumed. One outside the limit only takes room.
    // A copy kept as it is will not be upgraded, and one kept by now
    // (downloaded, or promoted from the media cache) needs no download, so
    // their partials only take room.
    final kept = await _kept.keptVersions();
    final live = {
      for (final c in wanted)
        if (limitKeeps == null || limitKeeps.contains(c.contentHash)) ...[
          if (!keepAsIs.contains(c.contentHash) && _needsFetch(c, kept))
            _partialName(c),
          if (c.hasThumb) '${c.contentHash}$_thumbSuffix',
        ],
    };
    for (final name in await _kept.partialHashes()) {
      if (!live.contains(name)) await _kept.discardPartial(name);
    }
    await _sweepDaily();
  }

  /// Wakes the keeper when the earliest failed download among [wanted] is
  /// due again.
  Future<void> _scheduleRetry(Set<String> wanted) async {
    final next = await _failures.nextAttempt(among: wanted);
    // One already due was held back by a gate (offline, waiting for Wi-Fi,
    // low storage) or needs no download: the gate's own trigger brings the
    // keeper back. A timer for it would fire at once, pass after pass.
    if (next == null || _disposed || !next.isAfter(_clock.now())) return;
    _scheduledRetryAt = next;
    _retryTimer?.cancel();
    _retryTimer = Timer(
      next.difference(_clock.now()) + const Duration(seconds: 1),
      () => unawaited(reconcile()),
    );
  }

  Future<void> _sweepDaily() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final now = _clock.now().millisecondsSinceEpoch;
    final last = prefs.getInt(lastSweepKey) ?? 0;
    if (now - last < const Duration(days: 1).inMilliseconds) return;
    await _kept.dropMissing();
    await prefs.setInt(lastSweepKey, now);
  }

  /// Removes every kept copy of [type], its partial downloads and its
  /// failures: the diver turned its switch off. A copy no row names any more
  /// (its item was deleted) goes too, as it belongs to no switch; with no
  /// store attached no pass would ever remove it. Waits for a pass under
  /// way, so nothing it writes outlives the removal.
  Future<void> removeType(MediaType type) =>
      _exclusively(() => _removeType(type));

  /// Removes every kept copy, partial and failure, after any pass under way.
  Future<void> removeAll() => _exclusively(_removeAll);

  void dispose() {
    _disposed = true;
    _cancel = true;
    _retryTimer?.cancel();
    _status.close();
  }
}

enum _Outcome { kept, failed, cancelled, lowStorage }
