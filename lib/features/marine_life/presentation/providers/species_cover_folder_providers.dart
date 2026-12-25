import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/domain/species_cover_folder_plan.dart';
import 'package:submersion/features/marine_life/domain/species_file_matcher.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/media/data/services/media_file_types.dart';

/// Where setting species covers from a folder stands (issue #5694). While
/// the folder is scanned the provider is loading.
sealed class FolderCoverState {
  const FolderCoverState();
}

/// The folder is gone, or this app may not read it.
class FolderCoverUnreadable extends FolderCoverState {
  const FolderCoverUnreadable();
}

/// The matches, for the diver to look over. Nothing is written yet.
class FolderCoverReview extends FolderCoverState {
  const FolderCoverReview(
    this.plan, {
    required this.scan,
    this.partial = false,
  });
  final FolderCoverPlan plan;

  /// The reading of the folder this came from, a new object each time, so
  /// that a file edited since the last one is drawn anew.
  final Object scan;

  /// Whether the folder may hold more files than one scan reads
  /// ([maxScannedMediaFiles]), so the plan is not all of it.
  final bool partial;
}

/// Covers are being set, one after another.
class FolderCoverSetting extends FolderCoverState {
  const FolderCoverSetting({required this.done, required this.total});
  final int done;
  final int total;
}

/// Every ticked cover was tried.
class FolderCoverDone extends FolderCoverState {
  const FolderCoverDone({required this.count, required this.failures});

  /// How many covers were set.
  final int count;

  /// The files that could not be used, each with its error.
  final Map<String, Object> failures;
}

/// Lists the photos and videos under a folder, off the main isolate. Throws a
/// [FileSystemException] for a folder that is gone or may not be read.
final folderPhotoScannerProvider =
    Provider<Future<List<String>> Function(String folder)>(
      (ref) => (folder) async {
        // The scan itself takes a missing folder for an empty one.
        if (!await Directory(folder).exists()) {
          throw FileSystemException('Folder not found', folder);
        }
        return compute(scanFolderForMediaFiles, folder);
      },
    );

/// Scans one folder for pictures named after species and, once the diver
/// confirms, makes the ticked ones covers.
final speciesCoverFolderProvider = AsyncNotifierProvider.autoDispose
    .family<SpeciesCoverFolderNotifier, FolderCoverState, String>(
      SpeciesCoverFolderNotifier.new,
      retry: (_, _) => null,
    );

class SpeciesCoverFolderNotifier extends AsyncNotifier<FolderCoverState> {
  SpeciesCoverFolderNotifier(this.folder);

  final String folder;
  final _log = LoggerService.forClass(SpeciesCoverFolderNotifier);

  /// The diver the review shows and the covers go to, whoever is chosen
  /// while the page is open.
  late String _diverId;

  /// The covers the species had when the list was made. One a sync or an
  /// agent sets while the page is open is not on it, so is not replaced.
  late Map<String, SpeciesCover> _covers;

  /// Everything is read once: a review that rebuilt itself after a cover was
  /// set, or a sync landed, would drop the diver's choices.
  @override
  Future<FolderCoverState> build() async {
    final List<String> files;
    try {
      files = await ref.read(folderPhotoScannerProvider)(folder);
    } on FileSystemException catch (e, stackTrace) {
      _log.warning(
        'Could not read the folder of covers',
        error: e,
        stackTrace: stackTrace,
      );
      return const FolderCoverUnreadable();
    }
    // Read with the pictures, which are the current diver's.
    final diverId = ref.read(currentDiverIdProvider);
    if (diverId == null) throw StateError('No current diver');
    _diverId = diverId;
    // The Species page behind this one holds these paused, so they answer
    // from before the covers the last folder set unless they catch up.
    final container = ref.container;
    // Before the pictures: a cover set between the two is then kept.
    _covers = await container.awaitCaughtUpFuture(speciesCoversProvider.future);
    final (species, pictures, complete) = await (
      container.awaitCaughtUpFuture(allSpeciesProvider.future),
      container.awaitCaughtUpFuture(speciesPicturesProvider.future),
      container.awaitCaughtUpFuture(speciesPicturesCompleteProvider.future),
    ).wait;
    return FolderCoverReview(
      buildFolderCoverPlan(
        matches: matchFilesToSpecies(files.where(isLinkablePhotoPath), species),
        species: species,
        pictures: pictures,
        picturesComplete: complete,
      ),
      scan: Object(),
      partial: files.length >= maxScannedMediaFiles,
    );
  }

  void toggle(String speciesId) => _changePlan(
    (plan) =>
        plan.updating(speciesId, (row) => row.copyWith(ticked: !row.ticked)),
  );

  void toggleSection({required bool covered, required bool ticked}) =>
      _changePlan(
        (plan) => plan.tickingSection(covered: covered, ticked: ticked),
      );

  /// Makes [path] the file that would become the cover of [speciesId].
  void choose(String speciesId, String path) => _changePlan(
    (plan) => plan.updating(speciesId, (row) => row.copyWith(chosen: path)),
  );

  void _changePlan(FolderCoverPlan Function(FolderCoverPlan plan) change) {
    if (state.value case FolderCoverReview(
      :final plan,
      :final scan,
      :final partial,
    )) {
      state = AsyncData(
        FolderCoverReview(change(plan), scan: scan, partial: partial),
      );
    }
  }

  /// Sets the ticked covers one after another. A file that fails is reported
  /// and the rest go on; leaving the page stops after the current one.
  Future<void> apply() async {
    final review = state.value;
    if (review is! FolderCoverReview) return;
    final rows = [
      for (final row in review.plan.rows)
        if (row.ticked) row,
    ];
    final adopter = ref.read(speciesCoverAdopterProvider);
    final failures = <String, Object>{};
    for (final (index, row) in rows.indexed) {
      if (!ref.mounted) return;
      state = AsyncData(FolderCoverSetting(done: index, total: rows.length));
      try {
        await adopter.adoptFile(
          diverId: _diverId,
          speciesId: row.species.id,
          path: row.chosen,
          replacing: _covers[row.species.id],
        );
      } catch (e) {
        // The adopter has logged it, and left the species' old cover.
        failures[row.chosen] = e;
      }
    }
    if (!ref.mounted) return;
    state = AsyncData(
      FolderCoverDone(count: rows.length - failures.length, failures: failures),
    );
  }
}
