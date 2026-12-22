import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/data/services/dive_gallery_lookup.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/features/media/domain/entities/import_candidate.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/pages/media_import_review_page.dart';
import 'package:submersion/features/media/presentation/pages/photo_picker_page.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/helpers/asset_import_candidate.dart';
import 'package:submersion/features/media/presentation/helpers/offer_site_review_after_import.dart';

/// The dive-less import, started by the Media section's Import button
/// (#4587) and by files dropped on the app window with no dive or site to
/// go to (importDroppedMedia): launches the three-tab picker with
/// no dive context, then hands the picked assets to [MediaImportReviewPage].
/// Nothing is written until the user confirms, and only assets resolved to a
/// dive or a site are imported.
///
/// Statics only: the Import tab this once rendered is now a button. The name
/// stays so its callers (the drop import, the species import) need no
/// rename.
abstract final class MediaImportView {
  /// Lower bound of the gallery tab's date window for a dive-less import.
  ///
  /// The mobile picker turns this into a hard photo_manager
  /// `DateTimeCond(min:)`, so a "recent enough" sentinel would quietly hide
  /// everything older -- scanned film and slide libraries being exactly the
  /// media a diver back-fills. Epoch is photo_manager's own no-lower-bound
  /// value (`DateTimeCond.def()`), so it reads as unbounded to the native
  /// query rather than as an arbitrary cutoff.
  static final DateTime libraryWindowStart =
      DateTime.fromMillisecondsSinceEpoch(0);

  // coverage:ignore-start
  // showPhotoPicker drives a full-screen page tied to photo_manager and the
  // platform photo library, which flutter_test cannot drive; tests reach
  // launchImport through its `pick` seam instead.
  static Future<List<AssetInfo>> _pick(
    BuildContext context, {
    List<String>? initialFilePaths,
  }) async {
    // No dive context: there is no meaningful date window, so the gallery
    // tab gets an unbounded one (desktop file dialogs ignore it entirely).
    final selected = await showPhotoPicker(
      context: context,
      diveStartTime: libraryWindowStart,
      diveEndTime: DateTime.now().add(const Duration(days: 1)),
      buffer: Duration.zero,
      initialFilePaths: initialFilePaths,
    );
    return selected ?? const [];
  }
  // coverage:ignore-end

  /// Imports the resolved assets, one service call per dive and per site.
  /// A failing group never blocks another: a throw inside one group is
  /// recorded against that group's assets and the loop moves on.
  ///
  /// A photo going to a dive first gets the time its dive calls for: see
  /// [DiveGalleryLookup.correctedForDive]. Sites have no times to match.
  ///
  /// Shared with the species import, which tags the rows this creates.
  static Future<ImportReviewResult> importResolved({
    required MediaImportService service,
    required DiveRepository diveRepository,
    required PhotoPickerService photoPickerService,
    required List<AssetInfo> assets,
    required Map<String, MediaAttachTarget> targets,
  }) async {
    final byId = {for (final a in assets) a.id: a};
    final byDive = <String, List<AssetInfo>>{};
    final bySite = <String, List<AssetInfo>>{};
    final byEquipment = <EquipmentAttachTarget, List<AssetInfo>>{};
    final byCenter = <String, List<AssetInfo>>{};
    final unplaced = <AssetInfo>[];
    for (final MapEntry(:key, :value) in targets.entries) {
      final asset = byId[key];
      if (asset == null) continue;
      switch (value) {
        case DiveAttachTarget(:final diveId):
          byDive.putIfAbsent(diveId, () => []).add(asset);
        case SiteAttachTarget(:final siteId):
          bySite.putIfAbsent(siteId, () => []).add(asset);
        case EquipmentAttachTarget():
          byEquipment.putIfAbsent(value, () => []).add(asset);
        case DiveCenterAttachTarget(:final diveCenterId):
          byCenter.putIfAbsent(diveCenterId, () => []).add(asset);
        case UnplacedAttachTarget():
          unplaced.add(asset);
        // The library review never offers a trip: only a trip's own picker
        // targets one (issue #1746), and that picker holds its rows.
        case TripAttachTarget():
          break;
      }
    }

    var linked = 0;
    final importedIds = <String>[];
    final failures = <String, String>{};

    void failGroup(List<AssetInfo> group, Object reason) {
      for (final a in group) {
        failures[a.id] = reason.toString();
      }
    }

    for (final MapEntry(:key, :value) in byDive.entries) {
      try {
        final dive = await diveRepository.getDiveById(key);
        if (dive == null) {
          failGroup(value, 'dive $key no longer exists');
          continue;
        }
        final (entryTime, exitTime) = TripMediaScanner.diveBounds(dive);
        final result = await service.importPhotosForDive(
          selectedAssets: await DiveGalleryLookup.correctedForDive(
            assets: value,
            windowStart: entryTime.subtract(DivePhotoMatcher.preBuffer),
            windowEnd: exitTime.add(DivePhotoMatcher.postBuffer),
            photoPickerService: photoPickerService,
          ),
          dive: dive,
        );
        linked += result.imported.length;
        importedIds.addAll(result.imported.map((m) => m.id));
        failures.addAll(result.failures);
      } catch (e) {
        failGroup(value, e);
      }
    }
    for (final MapEntry(:key, :value) in bySite.entries) {
      try {
        final result = await service.importPhotosForSite(
          selectedAssets: value,
          siteId: key,
        );
        linked += result.imported.length;
        importedIds.addAll(result.imported.map((m) => m.id));
        failures.addAll(result.failures);
      } catch (e) {
        failGroup(value, e);
      }
    }
    for (final MapEntry(:key, :value) in byEquipment.entries) {
      try {
        final result = await service.importPhotosForEquipment(
          selectedAssets: value,
          equipmentId: key.equipmentId,
          observationId: key.observationId,
        );
        linked += result.imported.length;
        importedIds.addAll(result.imported.map((m) => m.id));
        failures.addAll(result.failures);
      } catch (e) {
        failGroup(value, e);
      }
    }
    for (final MapEntry(:key, :value) in byCenter.entries) {
      try {
        final result = await service.importPhotosForDiveCenter(
          selectedAssets: value,
          diveCenterId: key,
        );
        linked += result.imported.length;
        importedIds.addAll(result.imported.map((m) => m.id));
        failures.addAll(result.failures);
      } catch (e) {
        failGroup(value, e);
      }
    }
    if (unplaced.isNotEmpty) {
      try {
        final result = await service.importPhotosUnplaced(
          selectedAssets: unplaced,
        );
        linked += result.imported.length;
        importedIds.addAll(result.imported.map((m) => m.id));
        failures.addAll(result.failures);
      } catch (e) {
        failGroup(unplaced, e);
      }
    }
    return ImportReviewResult(
      linked: linked,
      linkedDiveIds: byDive.keys.toList(),
      skipped: assets.length - targets.length,
      failures: failures,
      importedIds: importedIds,
    );
  }

  /// Runs one dive-less import: the picker, then [MediaImportReviewPage] for
  /// whatever its Gallery tab returns. The Files and URL tabs link their own
  /// rows and close the picker with nothing to review.
  ///
  /// [initialFilePaths] opens the picker on the Files tab with those files
  /// staged, which is how a desktop drop on the Media section arrives
  /// (issue #2488). [pick] replaces the picker entirely, for tests.
  static Future<void> launchImport(
    BuildContext context,
    WidgetRef ref, {
    List<String>? initialFilePaths,
    Future<List<AssetInfo>> Function(BuildContext context)? pick,
  }) async {
    final assets =
        await (pick?.call(context) ??
            _pick(context, initialFilePaths: initialFilePaths));
    if (assets.isEmpty || !context.mounted) return;
    final candidates = [for (final a in assets) importCandidateForAsset(a)];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaImportReviewPage(
          candidates: candidates,
          allowUnplaced: true,
          onConfirm: (targets) async {
            final result = await importResolved(
              service: ref.read(mediaImportServiceProvider),
              diveRepository: ref.read(diveRepositoryProvider),
              photoPickerService: ref.read(photoPickerServiceProvider),
              assets: assets,
              targets: targets,
            );
            if (context.mounted) {
              await offerSiteReviewAfterImport(
                context,
                ref,
                result.linkedDiveIds,
              );
            }
            return result;
          },
        ),
      ),
    );
  }
}
