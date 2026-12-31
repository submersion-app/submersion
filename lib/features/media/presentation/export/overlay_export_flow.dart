import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/share_anchor.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/media/data/services/taken_share_files.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_prepare.dart';
import 'package:submersion/features/media/presentation/export/overlay_export_save.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/widgets/video_share_progress_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(OverlayExportDestination);

/// Where an export goes once written (issue #5143).
enum OverlayExportDestination { share, save }

typedef OverlayExportPrepare =
    Future<OverlayExportPreparation> Function(
      void Function(VideoShareProgress progress) onProgress,
      ColorEncodeCancel cancel,
      int Function() backgroundEntries,
    );

/// Exports [items] with the overlay [choices] asks for and sends the copies
/// to the [requested] destination (issue #5143): the share sheet, or where
/// this device keeps photos. A spinner, or the video progress dialog with Cancel,
/// shows while it works, as for Share; the app going into the background
/// stops it the way it stops a shared video. Skipped and failed items are
/// counted in the message after. Where the share sheet takes no files
/// (Linux), a share saves them instead (issue #3606).
///
/// [anchor] is the iPad share popover's origin. [prepare], [share] and
/// [save] are for tests.
///
/// Returns whether any copy reached its destination.
Future<bool> exportWithOverlays(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
  OverlayExportChoices choices,
  OverlayExportDestination requested, {
  Rect? anchor,
  OverlayExportPrepare? prepare,
  Future<void> Function(List<XFile> files, Rect? anchor)? share,
  Future<bool> Function(List<XFile> files)? save,
}) async {
  if (!demoSealGuard(context, DemoSealedFeature.share)) return false;
  final destination = canShareFiles ? requested : OverlayExportDestination.save;
  final l10n = context.l10n;
  final locale = Localizations.localeOf(context);
  final theme = Theme.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final origin = anchor ?? shareAnchorFrom(context);
  final cancel = ColorEncodeCancel();
  final progress = ValueNotifier(const VideoShareProgress(index: 1, total: 1));
  // Only phones stop an app's encoding when it leaves the screen.
  final systemStopsEncodes = HostPlatform.isIOS || HostPlatform.isAndroid;
  var backgroundEntries = 0;
  final lifecycle = AppLifecycleListener(
    onHide: () {
      if (systemStopsEncodes) backgroundEntries++;
    },
  );

  // The video dialog, with its Cancel, only when a video will be encoded.
  final hasEncoder = ref.read(colorEncoderProvider) != null;
  final encodesVideo = items.any(
    (i) => i.isVideo && canExportWithOverlays(i, hasEncoder: hasEncoder),
  );
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    // Back would close the dialog this flow closes itself when it is done,
    // which then pops the page underneath instead.
    builder: (_) => PopScope(
      canPop: false,
      child: encodesVideo
          ? VideoShareProgressDialog(
              progress: progress,
              onCancel: cancel.cancel,
            )
          : const Center(child: CircularProgressIndicator()),
    ),
  );
  var dialogVisible = true;
  void dismissDialog() {
    if (!dialogVisible || !context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    dialogVisible = false;
  }

  void tell(String message) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  try {
    final prepared =
        await (prepare ??
            (onProgress, cancel, entries) => prepareOverlayExport(
              ref,
              items,
              choices,
              l10n: l10n,
              locale: locale,
              theme: theme,
              onProgress: onProgress,
              cancel: cancel,
              backgroundEntries: entries,
            ))((p) => progress.value = p, cancel, () => backgroundEntries);
    dismissDialog();
    switch (prepared) {
      case OverlayExportCancelled():
        return false;
      case OverlayExportInterrupted():
        tell(l10n.media_share_videoInterrupted);
        return false;
      case OverlayExportReady(
        :final files,
        :final written,
        :final failed,
        :final skipped,
      ):
        if (files.isEmpty) {
          tell(
            failed > 0
                ? l10n.media_overlayExport_failed(failed)
                : l10n.media_overlayExport_nothing,
          );
          return false;
        }
        var delivered = true;
        if (destination == OverlayExportDestination.share) {
          await (share ?? _shareFiles)(files, origin);
        } else {
          // Before anything is awaited: another export of the same items,
          // made while a folder picker is open, writes to these paths too.
          final taken = TakenShareFiles.take(files);
          final paths = {for (final file in files) file.path};
          final unused = written.where((c) => !paths.contains(c.path)).toList();
          try {
            if (unused.isNotEmpty) await deleteShareCopies(unused);
            delivered = await (save ?? saveExportedFiles)(taken.files);
          } on Object catch (e, stackTrace) {
            // A refused photo library or an unwritable folder: said plainly,
            // the details only in the log.
            _log.warning(
              'Saving an export failed',
              error: e,
              stackTrace: stackTrace,
            );
            tell(l10n.media_overlayExport_saveFailed);
            return false;
          } finally {
            // Saved, called off or failed, the copies in the temp folder (a
            // 4K clip each) are not needed: a new Save writes them again.
            // Share keeps them, as the share sheet reads them after this
            // returns.
            await taken.delete();
          }
        }
        final lines = [
          if (delivered && destination == OverlayExportDestination.save)
            l10n.media_overlayExport_saved,
          if (skipped > 0) l10n.media_overlayExport_done(files.length, skipped),
          if (failed > 0) l10n.media_overlayExport_failed(failed),
        ];
        if (lines.isNotEmpty) tell(lines.join('\n'));
        return delivered;
    }
  } catch (e) {
    dismissDialog();
    tell(l10n.media_photoViewer_failedToShare(e.toString()));
    return false;
  } finally {
    lifecycle.dispose();
    progress.dispose();
  }
}

Future<void> _shareFiles(List<XFile> files, Rect? origin) => SharePlus.instance
    .share(ShareParams(files: files, sharePositionOrigin: origin));
