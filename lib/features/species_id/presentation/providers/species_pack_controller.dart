import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_downloader.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/pack_names_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Where the model pack stands on this device, for the settings page.
sealed class SpeciesPackState {
  const SpeciesPackState();
}

class PackChecking extends SpeciesPackState {
  const PackChecking();
}

class PackUnsupported extends SpeciesPackState {
  const PackUnsupported(this.reason);
  final VisionAvailability reason;
}

class PackNotPublished extends SpeciesPackState {
  const PackNotPublished();
}

/// A pack is published, but with no models for this device's engine.
class PackNotForThisDevice extends SpeciesPackState {
  const PackNotForThisDevice();
}

class PackNeedsAppUpdate extends SpeciesPackState {
  const PackNeedsAppUpdate();
}

class PackNotInstalled extends SpeciesPackState {
  const PackNotInstalled({required this.bytes, required this.resumable});

  /// What the download would be.
  final int bytes;

  /// Part of it is already on the device from an earlier attempt.
  final bool resumable;
}

class PackDownloading extends SpeciesPackState {
  const PackDownloading({required this.received, required this.total});
  final int received;
  final int total;
}

/// Downloaded: unpacking the models and preparing them for this device.
class PackInstalling extends SpeciesPackState {
  const PackInstalling();
}

class PackInstalled extends SpeciesPackState {
  const PackInstalled({
    required this.version,
    required this.bytes,
    this.updateBytes,
    this.credits = const [],
  });

  final String version;

  /// On disk.
  final int bytes;

  /// The size of a newer published pack, when there is one.
  final int? updateBytes;
  final List<PackCredit> credits;
}

class PackFailed extends SpeciesPackState {
  const PackFailed({required this.reason, required this.bytes});
  final PackDownloadFailure reason;
  final int bytes;
}

final speciesPackManifestClientProvider = Provider<SpeciesPackManifestClient>(
  (ref) => SpeciesPackManifestClient(),
);

final speciesPackDownloaderProvider = Provider<SpeciesPackDownloader>(
  (ref) => SpeciesPackDownloader(),
);

/// Checks, downloads, installs and removes the model pack (issue #4668).
class SpeciesPackController extends Notifier<SpeciesPackState> {
  SpeciesPackManifest? _published;
  var _cancelled = false;

  /// Whether the check under way has read the published manifest. Only
  /// one check runs at a time, so it is that check's own.
  var _fetched = false;
  final _log = LoggerService.forClass(SpeciesPackController);

  /// The published manifest the last check read, if it read one: what the
  /// diver model offer is worked out against (issue #5887).
  SpeciesPackManifest? get published => _published;

  /// A download or install is under way: the page coming back must not
  /// replace its state, nor start a second one beside it.
  bool get _busy => state is PackDownloading || state is PackInstalling;

  @override
  SpeciesPackState build() => const PackChecking();

  /// The credits of the installed pack, else of the published one.
  List<PackCredit> get credits => switch (state) {
    final PackInstalled installed => installed.credits,
    _ => _published?.credits ?? const [],
  };

  /// Where the pack stands now. Never throws: an unexpected error ends
  /// as [PackFailed], so the page always leaves [PackChecking].
  ///
  /// A call while a check is under way waits for that one rather than
  /// starting another (the page opened during the background check), so
  /// two checks never download the names file at once.
  ///
  /// An installed pack shows at once, from the device: the network is
  /// asked only whether a newer one is published, and offline that answer
  /// can take the whole timeout (issue #5477).
  Future<void> refresh() => _check();

  /// After a file was taken into the installed pack (the diver model,
  /// issue #5887): its size on disk is read again.
  Future<void> packSizeChanged() async {
    final shown = state;
    if (shown is! PackInstalled) return;
    final bytes = await ref.read(speciesPackStoreProvider).sizeBytes();
    final now = state;
    if (now is! PackInstalled || now.version != shown.version) return;
    _settle(
      PackInstalled(
        version: now.version,
        bytes: bytes,
        updateBytes: now.updateBytes,
        credits: now.credits,
      ),
    );
  }

  /// [refresh], completing with whether that check read the published
  /// manifest. A caller that joins a check under way gets its answer.
  Future<bool> _check() {
    if (_busy) return Future.value(false);
    return _refreshing ??= _guardedRefresh().whenComplete(
      () => _refreshing = null,
    );
  }

  Future<bool>? _refreshing;

  /// [refresh] after something changed the pack: a check already under way
  /// read the pack before the change, so it is waited out and a new one
  /// run.
  Future<void> _refreshAfterChange() async {
    await _refreshing;
    await refresh();
  }

  Future<bool> _guardedRefresh() async {
    _fetched = false;
    // Never while the pack is being removed: it would read or write it.
    await _removalDone();
    try {
      await _refresh();
    } on Object catch (e) {
      _log.warning('Could not check the marine life model', error: e);
      // Not a network failure: one of those is the manifest request's own
      // PackDownloadException. The page then blames no connection.
      _settle(
        const PackFailed(reason: PackDownloadFailure.malformed, bytes: 0),
      );
    }
    return _fetched;
  }

  /// A check's answer, unless a download or install began while it ran:
  /// that one's progress stays showing, so its button cannot start a
  /// second download into the same files.
  void _settle(SpeciesPackState next) {
    if (!_busy) state = next;
  }

  Future<void> _refresh() async {
    final engine = ref.read(visionEngineProvider);
    final availability = await engine.availability();
    if (availability != VisionAvailability.available) {
      _settle(PackUnsupported(availability));
      return;
    }
    final engineName = engine.engineName!;
    final store = ref.read(speciesPackStoreProvider);
    var installed = await store.installed();
    // The pack's size on disk: a walk over every file, so taken once
    // unless a republished manifest is adopted below.
    var bytes = 0;
    if (installed != null) {
      bytes = await store.sizeBytes();
      _settle(
        PackInstalled(
          version: installed.manifest.packVersion,
          bytes: bytes,
          // An update offered by the last check stays until this one
          // answers.
          updateBytes: switch (state) {
            PackInstalled(:final version, :final updateBytes)
                when version == installed.manifest.packVersion =>
              updateBytes,
            _ => null,
          },
          credits: installed.manifest.credits,
        ),
      );
    } else if (state is PackInstalled) {
      // Gone from the device (just removed): never shown as installed
      // while the network is asked what can be downloaded.
      _settle(const PackChecking());
    }
    SpeciesPackManifest? published;
    try {
      published = await ref.read(speciesPackManifestClientProvider).fetch();
      _fetched = true;
    } on PackDownloadException catch (e) {
      if (installed == null) {
        _settle(
          e.reason == PackDownloadFailure.unsupportedFormat
              ? const PackNeedsAppUpdate()
              : PackFailed(reason: e.reason, bytes: 0),
        );
        return;
      }
    } on Object catch (e) {
      // With a pack installed the check only looks for an update: its
      // failure must not hide the pack.
      if (installed == null) rethrow;
      _log.warning('Could not check for a newer marine life model', error: e);
    }
    _published = published;

    // A manifest republished for the installed pack, with only its naming
    // levels, their precision, its credits or its names changed, is taken
    // in place: at most the names file is downloaded (issues #4721, #5448).
    // Not while a download or install runs: it is replacing this pack.
    var adopted = false;
    if (!_busy &&
        installed != null &&
        published != null &&
        (installed.manifest.adoptableFrom(published, engine: engineName) ||
            await _namesMissing(installed, published))) {
      try {
        final names = await _downloadNewNames(installed, published);
        final from = installed;
        final to = published;
        // With identification paused: a changed diver model listed is
        // deleted first, and an analysis may be using it (issue #5887).
        // The pack is read again inside the change: the diver model's take
        // may have changed it while the names downloaded, and adopting from
        // the copy read before would drop a model just taken. A pack
        // replaced or removed meanwhile is not adopted into.
        installed = await ref
            .read(mediaIdentificationServiceProvider)
            .changePack<InstalledPack?>(() async {
              final now = await store.installed();
              if (now == null || now.directory != from.directory) return now;
              return store.adoptManifest(now, to, names: names);
            });
        ref.invalidate(installedSpeciesPackProvider);
        adopted = true;
        // New names: the species still named in English take them now.
        if (names != null) unawaited(ref.read(packSpeciesRenameProvider)());
      } on PackDownloadException catch (e) {
        // Taken at the next check: the names file is all it would download.
        // A network failure is not counted as read, so the background check
        // tries again at the next launch rather than a day later; one that
        // will fail again (a checksum, a size, a status) waits for the day.
        if (e.reason == PackDownloadFailure.network) _fetched = false;
        _log.warning('Could not download the pack names', error: e);
      } on FileSystemException catch (e) {
        _log.warning('Could not take the republished model manifest', error: e);
      }
    }
    if (adopted) bytes = await store.sizeBytes();

    if (installed != null) {
      final update =
          published != null &&
              published.packVersion != installed.manifest.packVersion &&
              published.supportsEngine(engineName)
          ? published.downloadBytesFor(engineName)
          : null;
      _settle(
        PackInstalled(
          version: installed.manifest.packVersion,
          bytes: bytes,
          updateBytes: update,
          credits: installed.manifest.credits,
        ),
      );
      return;
    }
    if (published == null) {
      _settle(const PackNotPublished());
    } else if (!published.supportsEngine(engineName)) {
      _settle(const PackNotForThisDevice());
    } else {
      _settle(
        PackNotInstalled(
          bytes: published.downloadBytesFor(engineName),
          resumable: await _hasPartial(published.packVersion),
        ),
      );
    }
  }

  /// How often [checkInBackground] reads the published manifest.
  static const backgroundInterval = Duration(hours: 24);

  /// Checks the published pack at app start, at most once a
  /// [backgroundInterval], when a pack is installed (issue #5448), so names
  /// and levels republished for it arrive without the diver opening its
  /// page. As [refresh] does, it takes a republished manifest in place and
  /// notes a newer pack as an update; it never downloads a new pack.
  /// Never throws.
  Future<void> checkInBackground({DateTime Function() now = _now}) async {
    if (_busy) return;
    try {
      if (await ref.read(speciesPackStoreProvider).installed() == null) {
        return;
      }
      final prefs = ref.read(sharedPreferencesProvider);
      final at = now();
      final last = prefs.getInt(SettingsKeys.speciesPackLastCheck);
      // A stored time ahead of the clock (the clock was set back) is due.
      final since = last == null
          ? null
          : at.difference(DateTime.fromMillisecondsSinceEpoch(last));
      if (since != null && !since.isNegative && since < backgroundInterval) {
        return;
      }
      // Only a check that read the manifest counts: not one that returned
      // before fetching (busy, or no engine).
      if (await _check()) {
        await prefs.setInt(
          SettingsKeys.speciesPackLastCheck,
          at.millisecondsSinceEpoch,
        );
      }
    } on Object catch (e) {
      _log.warning('Could not check the marine life model', error: e);
    }
  }

  static DateTime _now() => DateTime.now();

  /// Whether [published] is the manifest installed, names file and all,
  /// but that file is not on disk as it lists it: it is downloaded again
  /// rather than leaving every name in English until the next republish.
  /// Only for that manifest: any other change goes through
  /// [SpeciesPackManifestAdoption.adoptableFrom].
  Future<bool> _namesMissing(
    InstalledPack installed,
    SpeciesPackManifest published,
  ) async =>
      published == installed.manifest &&
      installed.manifest.namesEntry != null &&
      !await ref.read(speciesPackStoreProvider).hasNames(installed);

  /// The names file [published] lists, downloaded and verified beside
  /// [installed] when it is not the one installed (issue #5448); null when
  /// there is nothing new to download.
  Future<File?> _downloadNewNames(
    InstalledPack installed,
    SpeciesPackManifest published,
  ) async {
    final entry = published.namesEntry;
    if (entry == null) return null;
    if (entry == installed.manifest.namesEntry &&
        await ref.read(speciesPackStoreProvider).hasNames(installed)) {
      return null;
    }
    final dest = File(
      ref.read(speciesPackStoreProvider).namesDownloadPath(installed),
    );
    await ref
        .read(speciesPackDownloaderProvider)
        .downloadFile(
          url: ref.read(speciesPackManifestClientProvider).fileUrl(entry),
          file: entry,
          dest: dest,
        );
    return dest;
  }

  /// Downloads every file of the published pack for this device, then
  /// installs it. Resumes what an earlier attempt left.
  Future<void> download() async {
    final shown = _published;
    final engineName = ref.read(visionEngineProvider).engineName;
    if (_busy || shown == null || engineName == null) return;
    _cancelled = false;
    state = PackDownloading(
      received: 0,
      total: shown.downloadBytesFor(engineName),
    );
    // A check under way may still be writing the installed pack's names
    // and manifest, and a removal deleting it: both are waited out before
    // anything here touches the pack, and with this download showing a
    // check leaves the state alone.
    await _removalDone();
    await _refreshing;
    // The check waited for may have read a newer pack: that one is the
    // download, not the one the page showed before it.
    final latest = _published;
    final manifest = latest != null && latest.supportsEngine(engineName)
        ? latest
        : shown;
    final files = manifest.filesFor(engineName);
    final total = manifest.downloadBytesFor(engineName);
    state = PackDownloading(received: 0, total: total);
    final store = ref.read(speciesPackStoreProvider);
    final client = ref.read(speciesPackManifestClientProvider);
    final downloader = ref.read(speciesPackDownloaderProvider);
    try {
      // An update withdrawn while the page offered it: the version
      // installed is the latest, and there is nothing to download.
      final current = await store.installed();
      if (current != null &&
          current.manifest.packVersion == manifest.packVersion) {
        state = PackInstalled(
          version: current.manifest.packVersion,
          bytes: await store.sizeBytes(),
          credits: current.manifest.credits,
        );
        return;
      }
      final staging = await store.staging(manifest.packVersion);
      var done = 0;
      for (final file in files) {
        final dest = File(p.join(staging.path, file.name));
        // The downloader keeps a finished file only if its hash matches.
        await downloader.downloadFile(
          url: client.fileUrl(file),
          file: file,
          dest: dest,
          onProgress: (n) =>
              state = PackDownloading(received: done + n, total: total),
          isCancelled: () => _cancelled,
        );
        done += file.size;
      }
      state = const PackInstalling();
      // Before the install holds analysis: an engine can take minutes.
      await _fetchHardwareEngine(ref.read(visionEngineProvider));
      // With no analysis under way: install deletes the old version.
      final installed = await ref
          .read(mediaIdentificationServiceProvider)
          .changePack(() async {
            final pack = await store.install(manifest);
            await _prepare(pack);
            return pack;
          });
      ref.invalidate(installedSpeciesPackProvider);
      // The prepared models may now be compiled ones, at other paths.
      final ready = await store.installed() ?? installed;
      state = PackInstalled(
        version: ready.manifest.packVersion,
        bytes: await store.sizeBytes(),
        credits: ready.manifest.credits,
      );
      // Species synced in English from another device take the pack's
      // names now, not at the next launch (issue #5448).
      unawaited(ref.read(packSpeciesRenameProvider)());
    } on PackDownloadException catch (e) {
      if (e.reason == PackDownloadFailure.cancelled) {
        // Not a failure: back to what the page showed before, with what
        // was downloaded kept for a resume.
        state = const PackChecking();
        await _refreshAfterChange();
        return;
      }
      state = PackFailed(reason: e.reason, bytes: total);
    } on PackManifestException {
      state = PackFailed(reason: PackDownloadFailure.malformed, bytes: total);
    } on FileSystemException {
      state = PackFailed(reason: PackDownloadFailure.storage, bytes: total);
    } on Object catch (e) {
      _log.warning('Could not install the marine life model', error: e);
      state = PackFailed(reason: PackDownloadFailure.malformed, bytes: total);
    }
  }

  /// Loads the installed models once, so the engine prepares them for this
  /// device now (Core ML compiles them) rather than at the first photo.
  /// Models that do not load are removed: an installed pack must work.
  Future<void> _prepare(InstalledPack pack) async {
    final engine = ref.read(visionEngineProvider);
    try {
      await engine.load(
        VisionModels.fromManifest(
          pack.manifest,
          detectorPaths: pack.detectorPaths,
          classifierPath: pack.classifierPath,
          peopleDetectorPath: diverDetectionEnabled
              ? pack.peopleDetectorPath
              : null,
        ),
      );
    } on Object catch (e) {
      _log.warning('The installed marine life model does not load', error: e);
      await ref.read(speciesPackStoreProvider).remove();
      ref.invalidate(installedSpeciesPackProvider);
      throw const PackManifestException(
        PackManifestFailure.malformed,
        'the models do not load',
      );
    }
    await engine.unload();
  }

  /// Whether downloading the pack would also fetch a hardware engine
  /// (Windows ML on Windows), so the confirmation can say so first.
  Future<bool> downloadFetchesHardwareEngine() async {
    if (ref.read(visionEngineProvider) case final HardwareEngineSource source) {
      try {
        return await source.offersEngineToFetch();
      } on Object catch (e) {
        _log.warning('Could not ask for a hardware engine', error: e);
      }
    }
    return false;
  }

  /// Fetches the hardware engine [engine] offers (Windows ML on Windows),
  /// the one time the app uses the network for it, as the confirmation
  /// said. An engine that does not arrive leaves DirectML and the
  /// processor, so it never fails the install.
  Future<void> _fetchHardwareEngine(VisionEngine engine) async {
    if (engine case final HardwareEngineSource source) {
      try {
        if (await source.offersEngineToFetch()) {
          final arrived = await source.fetchEngine();
          _log.info('Hardware engine fetched with the pack: $arrived');
        }
      } on Object catch (e) {
        _log.warning('The hardware engine did not arrive', error: e);
      }
    }
  }

  void cancel() => _cancelled = true;

  Future<void> remove() async {
    // Never beside a download or install, whose files it would delete.
    if (_busy) return;
    if (_removing case final removal?) return removal;
    // Claimed before anything is awaited, so a download or remove asked
    // for from here on waits for this one; checks wait for it too.
    final removal = _removing = _removePack();
    try {
      await removal;
    } finally {
      if (identical(_removing, removal)) _removing = null;
    }
    await _refreshAfterChange();
  }

  /// The removal under way, which checks and downloads wait out.
  Future<void>? _removing;

  Future<void> _removePack() async {
    // A check under way could download the names back into the pack this
    // removes, so it is waited out first.
    await _refreshing;
    final store = ref.read(speciesPackStoreProvider);
    await ref.read(mediaIdentificationServiceProvider).changePack(store.remove);
    ref.invalidate(installedSpeciesPackProvider);
  }

  /// Waits for a removal under way, whether or not it succeeds: the caller
  /// then reads the pack as the removal left it.
  Future<void> _removalDone() async {
    try {
      await _removing;
    } on Object {
      // The removal's own caller sees its failure.
    }
  }

  Future<bool> _hasPartial(String packVersion) async {
    final root = await ref.read(speciesPackStoreProvider).root();
    final staging = Directory(p.join(root.path, '$packVersion.staging'));
    if (!await staging.exists()) return false;
    return !(await staging.list().isEmpty);
  }
}

final speciesPackControllerProvider =
    NotifierProvider<SpeciesPackController, SpeciesPackState>(
      SpeciesPackController.new,
    );
