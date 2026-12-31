import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/media_cache_settings.dart';
import 'package:submersion/features/media/data/network_cache_config.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/settings/presentation/providers/serial_preference_writes.dart';

/// How emptying the thumbnail disk cache went (issue #6008).
enum EmptyDiskCacheStatus {
  /// Every file and index row is gone.
  emptied,

  /// A file held open elsewhere (a locked file on Windows) survived. It is
  /// still in the index, and the space freed is less than the pool held.
  partlyEmptied,

  /// Nothing could be emptied, or there is no cache to empty.
  failed,
}

/// The outcome of emptying the thumbnail disk cache (issue #6008).
class EmptyDiskCacheResult {
  const EmptyDiskCacheResult(this.status, {this.freedBytes = 0});

  static const failed = EmptyDiskCacheResult(EmptyDiskCacheStatus.failed);

  final EmptyDiskCacheStatus status;

  /// What this clear freed, measured by the clear itself: zero when the
  /// pool was already empty, as for a second tap racing the first.
  final int freedBytes;
}

/// The media cache sizes: how much decoded image is kept in memory and how
/// much thumbnail is kept on disk (issue #3337).
///
/// Device-local like [MediaProvenanceBadgesNotifier], and for a stronger
/// reason than that one has: the right size is a property of the machine, so
/// a phone must not inherit a desktop's.
///
/// A memory change reaches the image cache at once. A disk change is stored
/// and the thumbnail pool is brought inside the new size straight away, so
/// lowering the slider frees the space now rather than at the next download.
class MediaCacheSettingsNotifier extends StateNotifier<MediaCacheSettings>
    with SerialPreferenceWrites {
  MediaCacheSettingsNotifier(
    SharedPreferences prefs, {
    void Function(int bytes)? applyMemoryCap,
    Future<void> Function()? onDiskCapChanged,
    Future<PoolClearResult> Function()? onEmptyDiskCache,
  }) : _prefs = prefs,
       _applyMemoryCap = applyMemoryCap ?? _applyToImageCache,
       _onDiskCapChanged = onDiskCapChanged,
       _onEmptyDiskCache = onEmptyDiskCache,
       super(MediaCacheSettings.fromPrefs(prefs));

  /// The defaults with nothing behind them, for a container without
  /// SharedPreferences. Changes still take effect; they are not stored.
  MediaCacheSettingsNotifier.unstored({
    MediaCacheSettings settings = const MediaCacheSettings(),
    void Function(int bytes)? applyMemoryCap,
  }) : _prefs = null,
       _applyMemoryCap = applyMemoryCap ?? _applyToImageCache,
       _onDiskCapChanged = null,
       _onEmptyDiskCache = null,
       super(settings);

  final SharedPreferences? _prefs;
  final void Function(int bytes) _applyMemoryCap;
  final Future<void> Function()? _onDiskCapChanged;

  /// Empties the pool and says what it freed (see `emptyThumbnailCache`).
  final Future<PoolClearResult> Function()? _onEmptyDiskCache;
  final _log = LoggerService.forClass(MediaCacheSettingsNotifier);

  static void _applyToImageCache(int bytes) =>
      applyMediaCacheCaps(memoryBytes: bytes);

  Future<void> _persist(String key, int mb) {
    final prefs = _prefs;
    if (prefs == null) return Future<void>.value();
    // The slider does not await a change, so writes go one at a time.
    return writeInTurn(() => prefs.setInt(key, mb));
  }

  Future<void> setMemoryCacheMb(int mb) async {
    final snapped = snapToCacheStep(
      mb,
      kMemoryCacheStepsMb,
      fallback: kDefaultMemoryCacheMb,
    );
    if (snapped == state.memoryCacheMb) return;
    state = state.copyWith(memoryCacheMb: snapped);
    _applyMemoryCap(state.memoryCacheBytes);
    await _persist(kMediaMemoryCacheMbKey, snapped);
  }

  /// Empties the thumbnail disk cache. [EmptyDiskCacheResult.failed] when it
  /// could not be, or there is no cache behind this notifier. Never throws:
  /// the caller is a button.
  Future<EmptyDiskCacheResult> emptyDiskCache() async {
    final empty = _onEmptyDiskCache;
    if (empty == null) return EmptyDiskCacheResult.failed;
    try {
      final result = await empty();
      return EmptyDiskCacheResult(
        result.complete
            ? EmptyDiskCacheStatus.emptied
            : EmptyDiskCacheStatus.partlyEmptied,
        freedBytes: result.freedBytes,
      );
    } on Object catch (e, stackTrace) {
      _log.warning(
        'Could not empty the thumbnail cache',
        error: e,
        stackTrace: stackTrace,
      );
      return EmptyDiskCacheResult.failed;
    }
  }

  Future<void> setDiskCacheMb(int mb) async {
    final snapped = snapToCacheStep(
      mb,
      kDiskCacheStepsMb,
      fallback: kDefaultDiskCacheMb,
    );
    if (snapped == state.diskCacheMb) return;
    state = state.copyWith(diskCacheMb: snapped);
    await _persist(kMediaDiskCacheMbKey, snapped);
    // Eviction is housekeeping. The size is already stored and every cache
    // store reads it when it next evicts, so a failure here (no cache
    // database yet, a locked file) costs a delay, not the setting.
    try {
      await _onDiskCapChanged?.call();
    } on Object catch (e, stackTrace) {
      _log.warning(
        'Could not trim the thumbnail cache to its new size',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}

/// Defaults to the default sizes, with no storage behind it.
///
/// For the reason [mediaProvenanceBadgesProvider] gives: it must not reach
/// for [sharedPreferencesProvider], which throws in a container that did not
/// override it. `rootProviderOverrides` swaps in the stored-value notifier.
final mediaCacheSettingsProvider =
    StateNotifierProvider<MediaCacheSettingsNotifier, MediaCacheSettings>(
      (ref) => MediaCacheSettingsNotifier.unstored(),
    );
