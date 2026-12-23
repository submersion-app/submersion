import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/utils/share_anchor.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/document_import_service.dart';
import 'package:submersion/features/media/data/services/media_share_temp_file.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/attachment_details_page.dart';
import 'package:submersion/features/media/presentation/pages/document_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/site_media_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/services/files/picked_file_materializer.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';

/// Routes document attachments: PDFs to the in-app viewer, other formats
/// to the platform; and hosts the pick-and-attach flow shared by dives,
/// sites and equipment.
class DocumentOpenHelper {
  /// Route a tapped document: PDFs to the in-app viewer, everything else
  /// to the platform (desktop-open vs mobile-share duality).
  ///
  /// [editableSiteId] names the site a document is attached to, whose
  /// details (issue #1039) are then edited under the attachment's own lock
  /// (issue #4527); dive and equipment callers leave it null.
  static Future<void> open(
    BuildContext context,
    WidgetRef ref,
    MediaItem item, {
    String? editableSiteId,
  }) async {
    if (item.isPdf) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) =>
              DocumentViewerPage(item: item, editableSiteId: editableSiteId),
        ),
      );
      return;
    }
    // A document with no viewer opens its details, under the lock.
    if (editableSiteId != null) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) =>
              AttachmentDetailsPage(item: item, siteId: editableSiteId),
        ),
      );
      return;
    }
    await openExternally(context, ref, item);
  }

  /// Shares [item]'s file through the platform share sheet, anchored on
  /// iPad to the button whose [buttonContext] is given; says so when the
  /// file cannot be produced on this device, or the share fails. Where the
  /// sheet takes no files (Linux) a save dialog opens instead (issue #3606).
  static Future<void> share(
    BuildContext buttonContext,
    WidgetRef ref,
    MediaItem item,
  ) async {
    if (!demoSealGuard(buttonContext, DemoSealedFeature.share)) {
      return;
    }
    final l10n = buttonContext.l10n;
    // Resolved before the awaits below: the button is guaranteed mounted now.
    final anchor = shareAnchorFrom(buttonContext);
    // The save dialog does not block the app, so the page may be closed
    // while it is open; how the save went is still said.
    final messenger = ScaffoldMessenger.of(buttonContext);
    try {
      final resolved = await ref.read(mediaBytesProvider(item).future);
      if (resolved.isUnavailable || resolved.bytes == null) {
        if (buttonContext.mounted) {
          ScaffoldMessenger.of(buttonContext).showSnackBar(
            SnackBar(content: Text(l10n.media_photoViewer_cannotShare)),
          );
        }
        return;
      }
      if (!canShareFiles) {
        final saved = await saveBytesToFile(
          resolved.bytes!,
          item.shareFilename,
          dialogTitle: l10n.transfer_export_optionSaveTitle,
          mimeType: item.shareMimeType,
        );
        if (saved != null && messenger.mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.media_overlayExport_saved)),
          );
        }
        return;
      }
      final file = await writeShareTempFile(item, resolved.bytes!);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: item.shareMimeType)],
          sharePositionOrigin: anchor,
        ),
      );
    } catch (e) {
      if (canShareFiles ? buttonContext.mounted : messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              canShareFiles
                  ? l10n.media_photoViewer_failedToShare('$e')
                  : l10n.media_siteAttachment_saveError('$e'),
            ),
          ),
        );
      }
    }
  }

  // coverage:ignore-start
  // Shells out to Process.run / the platform share sheet; exercised by
  // manual desktop smoke tests.
  /// Resolves the document to a temp file and opens it outside the app:
  /// the platform opener on desktop, the share sheet on mobile.
  static Future<void> openExternally(
    BuildContext context,
    WidgetRef ref,
    MediaItem item,
  ) async {
    if (!demoSealGuard(context, DemoSealedFeature.share)) {
      return;
    }
    final l10n = context.l10n;
    // Captured before the awaits: on iPad this anchors the share popover to
    // whatever the caller tapped, instead of the middle of the screen.
    final anchor = shareAnchorFrom(context);
    final resolved = await ref.read(mediaBytesProvider(item).future);
    if (resolved.isUnavailable || resolved.bytes == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.media_documentViewer_unavailable)),
        );
      }
      return;
    }
    final file = await writeShareTempFile(item, resolved.bytes!);
    if (HostPlatform.isMacOS) {
      await Process.run('open', [file.path]);
    } else if (HostPlatform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', file.path]);
    } else if (HostPlatform.isLinux) {
      await Process.run('xdg-open', [file.path]);
    } else {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: item.shareMimeType)],
          sharePositionOrigin: anchor,
        ),
      );
    }
  }

  /// Opens the document picker and attaches the selection to exactly one
  /// of [diveId] / [siteId] by reference. Gear paperwork goes to the
  /// Documents library instead (issue #3333).
  static Future<void> pickAndAttach({
    required BuildContext context,
    required WidgetRef ref,
    String? diveId,
    String? siteId,
    MediaHoldSink? onHold,
  }) async {
    if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) {
      return;
    }
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: DocumentImportService.allowedExtensions,
    );
    if (result.isEmpty || !context.mounted) return;
    // identifier travels with path: on Android it is the SAF content URI of
    // the original, and path is only a local copy. The import service needs
    // the URI to take a persistable permission (issue #1002); it is null on
    // every other platform.
    //
    // file_picker 12 dropped PlatformFile.identifier and exposes the SAF URI
    // as `uri` instead, so a non-file scheme IS the identifier; a plain
    // file: pick has none, matching the old null on other platforms. It also
    // leaves `path` null for those picks, so materialize them rather than
    // skipping: silently dropping would make Attach document look like it
    // did nothing.
    final List<LocalPickedFile> local;
    try {
      local = await materializePickedFiles(result);
    } on PickedFileMaterializationException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.media_import_failedToImportError(e.toString()),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
      return;
    }
    final picked = [
      for (final f in local)
        (
          path: f.path,
          filename: f.name,
          identifier: f.uri.isScheme('file') ? null : f.uri.toString(),
        ),
    ];
    if (picked.isEmpty) return;

    try {
      final service = ref.read(documentImportServiceProvider);
      // A sitting on the dive (issue #4527) holds them until Save.
      if (onHold != null) {
        final prepared = await service.prepareDocuments(
          picked: picked,
          diveId: diveId,
          siteId: siteId,
        );
        onHold([
          for (final item in prepared)
            HeldMediaRow((item: item, enrichment: null)),
        ]);
        return;
      }
      final created = await service.importDocuments(
        picked: picked,
        diveId: diveId,
        siteId: siteId,
      );
      if (siteId != null) {
        ref.invalidate(mediaForSiteProvider(siteId));
        ref.invalidate(mediaCountForSiteProvider(siteId));
      }
      if (diveId != null) {
        ref.invalidate(mediaForDiveProvider(diveId));
        ref.invalidate(mediaCountForDiveProvider(diveId));
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.media_documentViewer_attached(created.length),
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.media_import_failedToImportError(e.toString()),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  // coverage:ignore-end
}
