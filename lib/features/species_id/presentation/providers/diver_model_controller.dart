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
  ) {
    if (!diverDetectionEnabled || installed == null) return null;
    final published = ref
        .read(speciesPackControllerProvider.notifier)
        .published;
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
    final installed = await ref.read(installedSpeciesPackProvider.future);
    final offer = _offer(installed);
    if (installed == null || offer == null) return;
    final (:published, :entry) = offer;
    _busy = true;
    _cancelled = false;
    state = DiverModelDownloading(0, entry.size);
    final store = ref.read(speciesPackStoreProvider);
    final dest = File(store.peopleModelDownloadPath(installed, published));
    try {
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
      await ref
          .read(mediaIdentificationServiceProvider)
          .changePack(() => store.adoptPeopleModel(installed, published, dest));
      _busy = false;
      ref.invalidate(installedSpeciesPackProvider);
      ref.invalidateSelf();
    } on PackDownloadException catch (e) {
      _busy = false;
      state = e.reason == PackDownloadFailure.cancelled
          ? DiverModelOffered(entry.size)
          : DiverModelFailed(e.reason, entry.size);
    } on PackManifestException catch (e) {
      _busy = false;
      _log.warning('The downloaded diver model was refused', error: e);
      state = DiverModelFailed(
        PackDownloadFailure.checksumMismatch,
        entry.size,
      );
    } on FileSystemException catch (e) {
      _busy = false;
      _log.warning('Could not take the diver model', error: e);
      state = DiverModelFailed(PackDownloadFailure.storage, entry.size);
    }
  }

  /// Stops a download under way; the offer stands.
  void cancel() => _cancelled = true;
}

final diverModelControllerProvider =
    NotifierProvider<DiverModelController, DiverModelState>(
      DiverModelController.new,
    );
