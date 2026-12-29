import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/services/export/shared/save_files_to_folder.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/share_anchor.dart';
import 'package:submersion/features/media/data/services/taken_share_files.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/helpers/browser_media_share.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/widgets/video_correction_failed_dialog.dart';
import 'package:submersion/features/media/presentation/widgets/video_share_progress_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

final _log = LoggerService.forClass(SharePreparation);

/// Prepares share files for [items] and opens the platform share sheet.
/// Photos go out with their colour correction, and a video with a
/// correction is re-encoded with it (issues #3520, #3521). Shared by the
/// full-screen viewers (single item) and the library selection bar
/// (multi-item).
///
/// [anchor] is the iPad share popover's origin; pass the share button's rect
/// (see `shareAnchorFrom`). Ignored on every other platform.
///
/// Returns whether the sheet was opened with at least one file. The library's
/// selection bar turns that into a [BulkActionOutcome], which is what makes
/// Share leave multi-select the way every other bulk action does (#1262).
/// Opening the sheet counts as done even if the diver then dismisses it:
/// share_plus only reports a dismissal on mobile, so trusting the status
/// would make the bar behave differently on desktop for no gain. Where the
/// sheet takes no files (Linux), they are saved to a folder instead (issue
/// #3606), and a cancelled folder picker does count as not done.
///
/// A browser downloads each item instead ([shareMediaItemsInBrowser]).
Future<bool> shareMediaItems(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items, {
  Rect? anchor,
}) {
  if (ref.read(deviceCapabilitiesProvider).isBrowser) {
    return shareMediaItemsInBrowser(context, ref, items);
  }
  return runShareFlow(
    context,
    anchor: anchor,
    // Only mobile systems stop an app's encoding when it leaves the screen;
    // a minimised desktop window keeps encoding.
    systemStopsEncodes: HostPlatform.isIOS || HostPlatform.isAndroid,
    // With its Cancel for a photo service's video too, whose original takes
    // minutes to download.
    showVideoProgress: shareShowsVideoProgress(ref, items),
    prepare: (onProgress, cancel, backgroundEntries) => prepareShareFiles(
      ref,
      items,
      onProgress: onProgress,
      cancel: cancel,
      backgroundEntries: backgroundEntries,
    ),
    originals: (failed) => originalShareFiles(ref, failed),
    requested: items.length,
  );
}

/// The dialogs around a share (issue #3521): a spinner, or the video
/// progress dialog with Cancel when [showVideoProgress], while [prepare]
/// works; then the share sheet (or a folder picker where it takes no files),
/// the "couldn't apply the colour correction" question when a video failed
/// (Share original adds [originals] of the failed videos), or the message that
/// the app going into the background stopped it.
///
/// Every file to share is a copy in the temp folder, which a save deletes.
/// [requested] is how many items were asked for, so that a save says how
/// many it had to leave out; null says nothing of them.
Future<bool> runShareFlow(
  BuildContext context, {
  required bool showVideoProgress,
  required Future<SharePreparation> Function(
    void Function(VideoShareProgress progress) onProgress,
    ColorEncodeCancel cancel,
    int Function() backgroundEntries,
  )
  prepare,
  required Future<List<XFile>> Function(List<MediaItem> failed) originals,
  Rect? anchor,
  int? requested,
  bool systemStopsEncodes = true,
}) async {
  if (!demoSealGuard(context, DemoSealedFeature.share)) {
    return false;
  }
  final l10n = context.l10n;
  // Falls back to [context] so callers that only have a page or bar context
  // still anchor somewhere sensible instead of the middle of the screen.
  // Resolved up front: the progress dialog below and the awaits after it can
  // outlive the widget that supplied it.
  final sharePositionOrigin = anchor ?? shareAnchorFrom(context);
  final cancel = ColorEncodeCancel();
  final progress = ValueNotifier(const VideoShareProgress(index: 1, total: 1));
  // An encode that fails or stops while the app is away was stopped by the
  // system (iOS suspends video encoding in the background), not by a fault:
  // count the trips away so each encode can tell whether one fell inside it.
  var backgroundEntries = 0;
  final lifecycle = AppLifecycleListener(
    onHide: () {
      if (systemStopsEncodes) backgroundEntries++;
    },
  );

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => showVideoProgress
        ? VideoShareProgressDialog(progress: progress, onCancel: cancel.cancel)
        : const Center(child: CircularProgressIndicator(color: Colors.white)),
  );

  // The dialog is popped before the platform call so the share sheet is not
  // raised behind a modal, which leaves the catch below with nothing of its
  // own to dismiss. Without this flag a throwing share popped a second time
  // and took the page the diver shared FROM with it.
  var dialogVisible = true;
  void dismissDialog() {
    if (!dialogVisible || !context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    dialogVisible = false;
  }

  try {
    final prepared = await prepare(
      (p) => progress.value = p,
      cancel,
      () => backgroundEntries,
    );
    dismissDialog();
    switch (prepared) {
      case ShareCancelled():
        return false;
      case ShareInterrupted():
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.media_share_videoInterrupted)),
          );
        }
        return false;
      case ShareReady(
        :final files,
        :final failedVideos,
        :final correctedCopies,
      ):
        var toShare = files;
        if (failedVideos.isNotEmpty) {
          final shareOriginal =
              context.mounted &&
              await showVideoCorrectionFailedDialog(
                context,
                failedCount: failedVideos.length,
              );
          if (!shareOriginal) {
            await deleteShareCopies(correctedCopies);
            return false;
          }
          try {
            toShare = [...files, ...await originals(failedVideos)];
          } on Object {
            await deleteShareCopies(correctedCopies);
            rethrow;
          }
        }
        if (toShare.isEmpty) {
          if (context.mounted) {
            _showError(context, l10n.media_photoViewer_cannotShare);
          }
          return false;
        }
        if (!canShareFiles) {
          if (!context.mounted) {
            await deleteShareCopies([
              ...correctedCopies,
              for (final file in toShare) File(file.path),
            ]);
            return false;
          }
          return await _saveInstead(
            context,
            toShare,
            correctedCopies,
            leftOut: requested == null ? 0 : requested - toShare.length,
          );
        }
        await SharePlus.instance.share(
          ShareParams(files: toShare, sharePositionOrigin: sharePositionOrigin),
        );
        return true;
    }
  } catch (e) {
    dismissDialog();
    if (context.mounted) {
      _showError(context, l10n.media_photoViewer_failedToShare(e.toString()));
    }
    return false;
  } finally {
    lifecycle.dispose();
    progress.dispose();
  }
}

/// Saves [files] to a folder the diver picks, where the share sheet takes no
/// files (issue #3606), then deletes them: they are temp copies, corrected or
/// not. Any of the prepared [copies] not among them goes too. [leftOut] items
/// could not be had, which the message says. Returns whether all [files] were
/// saved.
Future<bool> _saveInstead(
  BuildContext context,
  List<XFile> files,
  List<File> copies, {
  required int leftOut,
}) async {
  // First, before anything is awaited: another share of the same items, made
  // while the picker is open, writes to the paths these files have now.
  final taken = TakenShareFiles.take(files);
  final l10n = context.l10n;
  // Taken before the picker: it does not block the app, so the page or bar
  // that asked may be gone once it closes.
  final messenger = ScaffoldMessenger.of(context);
  final errorColor = Theme.of(context).colorScheme.error;
  try {
    final paths = {for (final file in files) file.path};
    final unused = copies.where((c) => !paths.contains(c.path)).toList();
    if (unused.isNotEmpty) await deleteShareCopies(unused);
    final saved = await saveFilesToFolder(
      taken.files,
      dialogTitle: l10n.settings_backups_saveToFolder,
    );
    if (saved && messenger.mounted) {
      final lines = [
        l10n.media_overlayExport_saved,
        if (leftOut > 0) l10n.media_overlayExport_done(files.length, leftOut),
      ];
      messenger.showSnackBar(SnackBar(content: Text(lines.join('\n'))));
    }
    return saved;
  } on Object catch (e, stackTrace) {
    _log.warning(
      'Saving shared media failed',
      error: e,
      stackTrace: stackTrace,
    );
    if (messenger.mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.media_siteAttachment_saveError('$e')),
          backgroundColor: errorColor,
        ),
      );
    }
    return false;
  } finally {
    // Unlike the share sheet, a save is done with the prepared copies (a
    // long clip each) once it returns.
    await taken.delete();
  }
}

void _showError(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: Theme.of(context).colorScheme.error,
    ),
  );
}
