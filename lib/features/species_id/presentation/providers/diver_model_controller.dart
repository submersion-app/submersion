import 'dart:io';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_downloader.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_pack_controller.dart';

/// The diver model offered to an installed pack (issue #5887).
sealed class DiverModelState {
  const DiverModelState();
}

/// Nothing to offer: no pack, no diver model published for it, the model
/// already held, or diver finding off.
class DiverModelNotOffered extends DiverModelState {
  const DiverModelNotOffered();
}

/// A republish of the installed pack lists a diver model of [bytes] this
/// device does not hold.
class DiverModelOffered extends DiverModelState {
  const DiverModelOffered(this.bytes);
  final int bytes;
}

class DiverModelDownloading extends DiverModelState {
  const DiverModelDownloading(this.received, this.total);
  final int received;
  final int total;
}

/// The model is being taken into the pack: past the point Cancel can
/// stop it.
class DiverModelInstalling extends DiverModelState {
  const DiverModelInstalling();
}

/// The download stopped for [reason]; offered again.
class DiverModelFailed extends DiverModelState {
  const DiverModelFailed(this.reason, this.bytes);
  final PackDownloadFailure reason;
  final int bytes;
}

/// Offers the diver model a republish of the installed pack adds, and
/// downloads it when the diver asks (issue #5887). Nothing downloads on its
/// own: the pack's background check only reads the manifest.
class DiverModelController extends Notifier<DiverModelState> {
  var _busy = false;
  var _cancelled = false;
  final _log = LoggerService.forClass(DiverModelController);

  @override
  DiverModelState build() {
    // Worked out again whenever the pack or the published manifest changes.
    ref.watch(speciesPackControllerProvider);
    final installed = ref.watch(installedSpeciesPackProvider).value;
    if (_busy) return stateOrNull ?? const DiverModelNotOffered();
    final offer = _offer(installed);
    return offer == null
        ? const DiverModelNotOffered()
        : DiverModelOffered(offer.entry.size);
  }

  /// The published manifest and its diver model file, when [installed]
  /// is offered one.
  ({SpeciesPackManifest published, PackFile entry})? _offer(
    InstalledPack? installed,
  ) => _offerFrom(
    installed,
    ref.read(speciesPackControllerProvider.notifier).published,
  );

  ({SpeciesPackManifest published, PackFile entry})? _offerFrom(
    InstalledPack? installed,
    SpeciesPackManifest? published,
  ) {
    if (!diverDetectionEnabled || installed == null) return null;
    final engine = ref.read(visionEngineProvider).engineName;
    if (published == null || engine == null) return null;
    if (!installed.manifest.offersPeopleModel(
      published,
      engine: engine,
      hasPeopleModel: installed.peopleDetectorPath != null,
    )) {
      return null;
    }
    final people = published.peopleDetectorFor(engine)!;
    final entry = published.fileNamed(
      SpeciesPackManifest.modelFile(people.detector.file, engine),
      engine,
    )!;
    return (published: published, entry: entry);
  }

  /// Downloads the offered model, checks it and takes it into the pack.
  Future<void> download() async {
    if (_busy) return;
    // Claimed before the first wait: a second tap while the pack is read
    // starts nothing beside this one.
    _busy = true;
    final InstalledPack? installed;
    try {
      installed = await ref.read(installedSpeciesPackProvider.future);
    } on Object {
      _busy = false;
      rethrow;
    }
    final offer = _offer(installed);
    if (installed == null || offer == null) {
      _busy = false;
      return;
    }
    final (:published, :entry) = offer;
    _cancelled = false;
    state = DiverModelDownloading(0, entry.size);
    final store = ref.read(speciesPackStoreProvider);
    // A take whose unpack failed left a zip in the pack: tried again as
    // is, so a retry costs no second download.
    final leftOver = store.peopleModelInPack(installed, published);
    final dest =
        leftOver ?? File(store.peopleModelDownloadPath(installed, published));
    var taken = false;
    try {
      if (leftOver == null) {
        await ref
            .read(speciesPackDownloaderProvider)
            .downloadFile(
              url: ref.read(speciesPackManifestClientProvider).fileUrl(entry),
              file: entry,
              dest: dest,
              onProgress: (received) {
                if (_busy) state = DiverModelDownloading(received, entry.size);
              },
              isCancelled: () => _cancelled,
            );
      }
      // Taken as the pack and the published manifest stand now: the
      // background check may have taken a republish during the download,
      // which the manifests read before it would undo.
      taken = await ref.read(mediaIdentificationServiceProvider).changePack(
        () async {
          // Cancel holds until here: through a wait for the photo being
          // analysed, and for a zip already in the pack, which skips the
          // transfer. A downloaded zip stays for the next tap.
          if (_cancelled) {
            throw const PackDownloadException(PackDownloadFailure.cancelled);
          }
          final now = await store.installed();
          // A check that could not read the published manifest meanwhile
          // (a timeout against the busy link) says nothing new: the one
          // this download was made for stands. Only a newer one cancels it.
          final offer = _offerFrom(
            now,
            ref.read(speciesPackControllerProvider.notifier).published ??
                published,
          );
          if (now == null ||
              offer == null ||
              offer.entry.sha256 != entry.sha256) {
            return false;
          }
          // From here the take runs to its end: the row drops Cancel.
          state = const DiverModelInstalling();
          await store.adoptPeopleModel(now, offer.published, dest);
          return true;
        },
      );
      if (!taken && leftOver == null && dest.existsSync()) {
        await dest.delete();
      }
      _busy = false;
      ref.invalidate(installedSpeciesPackProvider);
      ref.invalidateSelf();
    } on PackDownloadException catch (e) {
      state = e.reason == PackDownloadFailure.cancelled
          ? DiverModelOffered(entry.size)
          : DiverModelFailed(e.reason, entry.size);
    } on PackManifestException catch (e) {
      _log.warning('The downloaded diver model was refused', error: e);
      state = DiverModelFailed(
        PackDownloadFailure.checksumMismatch,
        entry.size,
      );
    } on FileSystemException catch (e) {
      _log.warning('Could not take the diver model', error: e);
      state = DiverModelFailed(PackDownloadFailure.storage, entry.size);
    } on Object catch (e) {
      _log.warning('Could not download the diver model', error: e);
      state = DiverModelFailed(PackDownloadFailure.network, entry.size);
    } finally {
      // Whatever ended it, the row takes taps again.
      _busy = false;
    }
    // Apart from the take: the model is in, whatever reading the pack's
    // size on disk does.
    if (taken) {
      try {
        await ref
            .read(speciesPackControllerProvider.notifier)
            .packSizeChanged();
      } on Object catch (e) {
        _log.warning('Could not read the pack size again', error: e);
      }
    }
  }

  /// Stops a download under way, or a take not yet begun; the offer
  /// stands.
  void cancel() => _cancelled = true;
}

final diverModelControllerProvider =
    NotifierProvider<DiverModelController, DiverModelState>(
      DiverModelController.new,
    );
