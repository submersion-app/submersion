import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/media_file_types.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/providers/files_tab_providers.dart';
import 'package:submersion/features/media/presentation/widgets/file_review_pane.dart';
import 'package:submersion/features/media/presentation/helpers/files_tab_staging.dart';
import 'package:submersion/features/media/presentation/helpers/picked_media_links.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/helpers/offer_site_review_after_import.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';

const _log = LoggerService('filesTab');

/// Files tab in the photo picker.
///
/// Phase 2 / Task 9: minimal skeleton with a "Pick files…" action that
/// runs EXIF extraction and stashes results in [filesTabNotifierProvider].
///
/// Phase 2 / Task 10: adds a "Pick a folder…" action that enumerates
/// eligible media files in a background isolate (via [compute]), an
/// auto-match-by-date checkbox, and routes extracted files through
/// [DivePhotoMatcher] before stashing the result.
///
/// Phase 2 / Task 11: review pane wired in via [FileReviewPane].
///
/// Commit flow (Task 13) layers on top.
///
/// Photos and videos: the picker uses `FileType.media`, the folder enumerator
/// admits `.mp4/.mov/.m4v`, and the commit loop persists each with its
/// [MediaType]. A picked file's capture time comes from its own metadata
/// (JPEG EXIF or the MP4/MOV `mvhd`) via the `ExifExtractor`, so both match
/// dives on every platform.
///
/// Playback caveat: `PhotoViewerPage` resolves a local-file video by
/// `localPath`, which is populated on macOS/Windows/Linux but null on iOS
/// (where only a security-scoped bookmark is stored). Local-file video
/// playback on iOS therefore still needs bookmark->path resolution; until
/// then an iOS-imported video matches and stores but shows the viewer's
/// video-unavailable state rather than playing.
class FilesTab extends ConsumerWidget {
  const FilesTab({super.key, this.target});

  /// What this picker session attaches its files to, when it has an owner.
  ///
  /// A [DiveAttachTarget] backs the review pane's "add all to this dive"
  /// action, and makes the commit button take the hand-picked files the date
  /// matcher rejected to that dive: the user picked them on it (a folder
  /// scan's stay out, see [FilesTabState.folderPaths]). Counting only the
  /// matched files left an Android video whose time could not be placed
  /// under a disabled "Link 0", seen but never saved (issue #5063).
  ///
  /// A [SiteAttachTarget] switches the tab out of dive mode entirely; see
  /// [_ownsEveryFile]. Null when the picker was opened with no owning entity
  /// (the library importer), where the matcher is the only thing that can
  /// assign one.
  final MediaAttachTarget? target;

  /// A site session drops every dive affordance: the auto-match checkbox,
  /// the matcher itself, the dive-grouped review pane, and the per-file
  /// assign actions.
  ///
  /// Dive matching against a site is not merely useless, it is wrong. A site
  /// has no time window, so the matcher compares the photo against every
  /// dive in the log and either finds nothing (the issue #1098 symptom: no
  /// group, therefore no commit button, therefore no way to save) or routes
  /// the photo to some dive the user never mentioned.
  /// A site or gear session (issue #3355): every file is the owner's, so the
  /// tab leaves dive mode.
  bool get _ownsEveryFile => target?.ownsEveryFile ?? false;

  /// The dive files may be manually assigned to, or null when there isn't
  /// one to offer.
  String? get _assignableDiveId => switch (target) {
    DiveAttachTarget(:final diveId) => diveId,
    SiteAttachTarget() ||
    TripAttachTarget() ||
    EquipmentAttachTarget() ||
    DiveCenterAttachTarget() ||
    UnplacedAttachTarget() ||
    null => null,
  };

  // coverage:ignore-start
  // FilePicker.pickFiles is a static method on package:file_picker; not
  // unit-testable from flutter_test without a custom DI seam. What happens to
  // the picked paths is [stageFilesForReview], covered by
  // files_tab_staging_test; the build() branches it drives (extraction
  // progress, empty/non-empty file lists) are covered by files_tab_test.
  Future<void> _pickFiles(BuildContext context) async {
    if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    // FileType.media admits both images and videos at the OS picker layer.
    // Their capture time is recovered by ExifExtractor (JPEG EXIF or the
    // MP4/MOV mvhd) so both match dives; see class doc. The Android options
    // report where each pick came from, so a photo the library holds is
    // linked there rather than to the cache copy file_picker makes, which
    // the OS may clear (issue #5400).
    final result = await FilePicker.pickFiles(
      type: FileType.media,
      androidOptions: pickedMediaAndroidOptions,
    );
    if (result.isEmpty) return;
    // Looking each pick up in the library takes platform calls: the tab
    // shows progress from here, not only once the metadata reads start. The
    // notifier is shared and outlives this page, so the progress is cleared
    // on every way out that does not reach staging, while this page is
    // still up: once it is gone a newer picker session may be staging, and
    // opening one clears what this one left.
    final notifier = container.read(filesTabNotifierProvider.notifier)
      ..setExtractionProgress(done: 0, total: result.length);
    void clearProgress() => notifier.setExtractionProgress(done: 0, total: 0);

    final PickedGalleryLinks picks;
    try {
      picks = await linkPicksToGallery(
        result,
        link: container.read(pickedMediaGalleryLinkProvider),
        alreadyLinkedIds: () => _galleryIdsOnDive(container),
        // Without photo access a library pick can only keep its cache copy.
        ensureAccess: () =>
            ensurePhotoAccess(container.read(photoPickerServiceProvider)),
      );
    } catch (_) {
      if (context.mounted) clearProgress();
      rethrow;
    }
    if (!context.mounted) return;
    if (picks.paths.isEmpty) clearProgress();
    if (picks.alreadyLinked > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.media_import_allAlreadyLinked(picks.alreadyLinked),
          ),
        ),
      );
    }
    if (picks.paths.isEmpty) return;
    await stageFilesForReview(
      container,
      picks.paths,
      target: target,
      isActive: () => context.mounted,
      galleryAssetIds: picks.assetIds,
    );
  }

  /// The library assets the dive this session is on already links, as
  /// this device knows them: what the Gallery tab leaves out, the Files tab
  /// leaves out too. Empty with no dive, or when they cannot be read, which
  /// only lets a duplicate through.
  Future<Set<String>> _galleryIdsOnDive(ProviderContainer container) async {
    final diveId = _assignableDiveId;
    if (diveId == null) return const {};
    try {
      return await container
          .read(linkedGalleryAssetsProvider)
          .idsOnThisDevice(
            await container
                .read(mediaRepositoryProvider)
                .getGalleryLinksForDive(diveId),
          );
    } on Object catch (error) {
      _log.warning('Could not read the dive\'s linked photos', error: error);
      return const {};
    }
  }

  Future<void> _pickFolder(BuildContext context) async {
    if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final dirPath = await FilePicker.getDirectoryPath();
    if (dirPath == null) return;

    // Enumerate eligible files in a background isolate so the main
    // isolate stays responsive on large folder trees.
    final paths = await compute(scanFolderForMediaFiles, dirPath);
    if (paths.isEmpty) return;

    await stageFilesForReview(
      container,
      paths,
      target: target,
      isActive: () => context.mounted,
      folderPaths: paths.toSet(),
    );
  }
  // coverage:ignore-end

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(filesTabNotifierProvider);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.upload_file),
                  label: Text(
                    context.l10n.media_photoPicker_files_pickFilesButton,
                  ),
                  // coverage:ignore-start
                  onPressed: () => _pickFiles(context),
                  // coverage:ignore-end
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.folder_open),
                  label: Text(
                    context.l10n.media_photoPicker_files_pickFolderButton,
                  ),
                  // coverage:ignore-start
                  onPressed: () => _pickFolder(context),
                  // coverage:ignore-end
                ),
              ),
            ],
          ),
          // Dives are not this session's business when a site is the target,
          // so the option is hidden rather than shown-and-ignored.
          if (!_ownsEveryFile)
            Row(
              children: [
                Checkbox(
                  value: state.autoMatchByDate,
                  onChanged: (_) => ref
                      .read(filesTabNotifierProvider.notifier)
                      .toggleAutoMatch(),
                ),
                Expanded(
                  child: Text(
                    context.l10n.media_photoPicker_files_autoMatchLabel,
                  ),
                ),
              ],
            ),
          if (state.isExtracting) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: state.totalToExtract == 0
                  ? null
                  : state.extractedCount / state.totalToExtract,
            ),
          ],
          const SizedBox(height: 24),
          Expanded(
            child: state.files.isEmpty
                ? Center(
                    child: Text(
                      context.l10n.media_photoPicker_files_emptyHint,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                : FileReviewPane(
                    state: state,
                    assignableDiveId: _assignableDiveId,
                    flat: _ownsEveryFile,
                  ),
          ),
          // Rendered for anything staged, disabled when nothing is
          // committable, rather than hidden. Hiding it (issue #1098) left a
          // user who had picked files staring at a screen with no way to
          // accept them and no explanation; the URL tab's always-present
          // "Add" is the convention being matched here.
          if (state.files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _committableCount(context, state) == 0
                      ? null
                      // coverage:ignore-start
                      : () => _commit(context, ref),
                  // coverage:ignore-end
                  child: Text(_commitLabel(context, state)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// How many staged files [FilesTabNotifier.commit] would actually persist.
  ///
  /// Opened from a dive, the hand-picked files the matcher could not place
  /// count too: they go to the dive (issue #5063). In a sitting on that dive,
  /// files matched to another dive do not: [FilesTabNotifier.heldRows] leaves
  /// them out. With no owner, the unmatched files count once the Unmatched
  /// group's chips send them to a site or keep them with no place: commit
  /// persists every one of them then (issue #5235).
  int _committableCount(BuildContext context, FilesTabState state) {
    if (_ownsEveryFile) return state.files.length;
    final diveId = _assignableDiveId;
    final unplaced = switch (target) {
      DiveAttachTarget() => state.unmatchedForTarget.length,
      // commit() persists the unmatched files only to a site or with no
      // place, so only those two targets count them.
      null
          when state.unmatchedTarget is SiteAttachTarget ||
              state.unmatchedTarget is UnplacedAttachTarget =>
        state.match.unmatched.length,
      _ => 0,
    };
    if (diveId != null && MediaHoldScope.maybeOf(context) != null) {
      return (state.match.matched[diveId]?.length ?? 0) + unplaced;
    }
    return state.match.totalFiles - state.match.unmatched.length + unplaced;
  }

  String _commitLabel(BuildContext context, FilesTabState state) {
    final count = _committableCount(context, state);
    // Only a site session names its destination; a gear session (issue
    // #3355) uses the plain label.
    return target is SiteAttachTarget
        ? context.l10n.media_photoPicker_files_attachToSiteButton(count)
        : context.l10n.media_photoPicker_files_linkButton(count);
  }

  // coverage:ignore-start
  // _commit drives `commit()` (covered separately in
  // files_tab_providers_test) and a SnackBar with an Undo action; both rely
  // on framework-driven async-with-context-mounted timing that flutter_test
  // can't deterministically pump without a real Navigator. Behaviour is
  // exercised by manual desktop smoke tests + by the notifier unit tests.
  Future<void> _commit(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(filesTabNotifierProvider.notifier);
    // Captured with the messenger and navigator: all three read from context,
    // which must not be touched after the await below.
    final l10n = context.l10n;
    // The picker uses a bare Scaffold, so this resolves to the root
    // ScaffoldMessenger, which outlives the pop below and shows the snackbar
    // on the dive-detail view we return to.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    // Opened from a sitting on a dive (issue #4527): its own files are
    // handed to the sitting, held until Save, and no other dive changes.
    final hold = MediaHoldScope.maybeOf(context);
    final dive = target;
    if (hold != null && dive is DiveAttachTarget) {
      final held = await notifier.heldRows(dive.diveId);
      hold([
        for (final row in held.rows)
          HeldMediaRow((item: row, enrichment: null)),
      ]);
      if (held.leftOut > 0) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.media_picker_otherDivesLeftOut(held.leftOut)),
          ),
        );
      }
      navigator.pop();
      return;
    }
    // Opened from a sitting on a site (issue #4527, phase 2): every file
    // is the site's, held until Save.
    final site = target;
    if (hold != null && site is SiteAttachTarget) {
      final rows = await notifier.heldSiteRows(site.siteId);
      hold([
        for (final row in rows) HeldMediaRow((item: row, enrichment: null)),
      ]);
      navigator.pop();
      return;
    }
    // Opened from a trip's sitting (issue #1746): every file is the trip's
    // own, held until Save.
    final trip = target;
    if (hold != null && trip is TripAttachTarget) {
      final rows = await notifier.heldTripRows(trip.tripId);
      hold([
        for (final row in rows) HeldMediaRow((item: row, enrichment: null)),
      ]);
      navigator.pop();
      return;
    }
    // Opened from a sitting on a gear item (issue #4527, phase 3, plan 6):
    // every file is the item's, or its check-in's, held until Save.
    final gear = target;
    if (hold != null && gear is EquipmentAttachTarget) {
      final rows = await notifier.heldEquipmentRows(
        gear.equipmentId,
        observationId: gear.observationId,
      );
      hold([
        for (final row in rows) HeldMediaRow((item: row, enrichment: null)),
      ]);
      navigator.pop();
      return;
    }
    // Opened from a sitting on a dive center (issue #1744): every file is
    // the center's, linked, held until Save.
    final center = target;
    if (hold != null && center is DiveCenterAttachTarget) {
      final rows = await notifier.heldDiveCenterRows(center.diveCenterId);
      hold([
        for (final row in rows) HeldMediaRow((item: row, enrichment: null)),
      ]);
      navigator.pop();
      return;
    }
    // commit() clears the staged state, so snapshot the dives first,
    // including the target dive when it takes the unmatched files.
    final staged = ref.read(filesTabNotifierProvider);
    final diveIds = {
      ...staged.match.matched.keys,
      if (dive is DiveAttachTarget && staged.unmatchedForTarget.isNotEmpty)
        dive.diveId,
    }.toList();
    final created = await notifier.commit(target: target);
    if (!context.mounted) return;
    // Both snackbars go to the root messenger and so are enqueued before the
    // pop, which is what keeps `ref` and `context` alive for the site-review
    // offer below; the messenger outlives the pop either way.
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          target is SiteAttachTarget
              ? l10n.media_photoPicker_files_attachedToSiteCount(created.length)
              : l10n.media_photoPicker_files_linkedCount(created.length),
        ),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(
          label: l10n.media_photoPicker_files_undo,
          onPressed: () => notifier.undoCommit(created),
        ),
      ),
    );
    if (!_ownsEveryFile) {
      await offerSiteReviewAfterImport(
        context,
        ref,
        diveIds,
        messenger: messenger,
      );
    }
    if (!context.mounted) return;
    // Return to the detail view now that the files are linked; the grid
    // refreshes reactively via mediaForDiveProvider's watchDiveDetailChanges,
    // and mediaForSiteProvider's invalidateSelfWhen(watchMediaChanges) does
    // the same for a site.
    navigator.pop();
  }

  // coverage:ignore-end
}
