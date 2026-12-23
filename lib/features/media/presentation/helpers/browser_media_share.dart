import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show Digest;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/platform/browser_downloads.dart';
import 'package:submersion/core/platform/compute/compute_jobs.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/media/data/browser_share/share_version.dart';
import 'package:submersion/features/media/data/browser_share/staged_copy.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/connector_video_share.dart';
import 'package:submersion/features/media/presentation/helpers/share_color_matrix.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/helpers/video_share_timeline.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/widgets/video_correction_failed_dialog.dart';
import 'package:submersion/features/media/presentation/widgets/video_share_progress_dialog.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('BrowserMediaShare');

/// How this browser saves files for the diver.
final browserDownloadsProvider = Provider<BrowserDownloads>(
  (ref) => createBrowserDownloads(),
);

/// Sharing [items] in a browser (issue #4169): each one downloads as a file
/// of its own, from the media store where a browser's media lives.
///
/// Returns whether anything was handed over; what could not be had is
/// counted in a message. Only a video from a store without named links takes
/// long enough to show how far it is, with Cancel.
Future<bool> shareMediaItemsInBrowser(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> items,
) async {
  if (!demoSealGuard(context, DemoSealedFeature.share)) return false;
  // A browser cannot re-encode a video. Asked first, so that nothing is
  // half done when the answer is no.
  final uncorrected = items
      .where((i) => !isConnectorVideo(i) && videoMayNeedCorrection(ref, i))
      .length;
  if (uncorrected > 0 &&
      !await showVideoCorrectionFailedDialog(
        context,
        failedCount: uncorrected,
      )) {
    return false;
  }
  if (!context.mounted) return false;

  final l10n = context.l10n;
  // Taken now: a download can outlast the page or bar that asked for it.
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final errorColor = Theme.of(context).colorScheme.error;
  final cancel = ColorEncodeCancel();
  final progress = ValueNotifier<VideoShareProgress?>(null);
  final ready = Completer<WidgetRef?>();
  final dialog = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _BrowserShareDialog(
      progress,
      onReady: (dialogRef) {
        if (!ready.isCompleted) ready.complete(dialogRef);
      },
      onCancel: cancel.cancel,
    ),
  );
  navigator.push(dialog);
  // The browser's Back swaps the router's pages without asking PopScope, and
  // takes the dialog with them: nothing would be left to stop the download.
  dialog.popped.then((_) {
    cancel.cancel();
    if (!ready.isCompleted) ready.complete(null);
  }).ignore();

  Object? problem;
  var done = 0;
  try {
    // Not [ref]: a resize or a turned phone can build the page that asked
    // afresh, and a widget's ref throws once the widget is gone. The dialog
    // lasts as long as the share does.
    final dialogRef = await ready.future;
    if (dialogRef == null) return false;
    final store = (await dialogRef.read(
      mediaStoreRuntimeProvider.future,
    ))?.store;
    final share = _BrowserShare(
      dialogRef,
      store: store,
      downloads: dialogRef.read(browserDownloadsProvider),
      cancel: cancel,
      progress: progress,
      stagedVideos: _stagesVideos(store)
          ? items.where((i) => i.isVideo && !isConnectorVideo(i)).length
          : 0,
    );
    for (final item in items) {
      if (cancel.isCancelled) break;
      try {
        if (await share.download(item)) done++;
      } on Object catch (e, stackTrace) {
        _log.warning(
          'Downloading media ${item.id} failed',
          error: e,
          stackTrace: stackTrace,
        );
        problem ??= e;
      }
    }
  } on Object catch (e, stackTrace) {
    _log.warning('Sharing media failed', error: e, stackTrace: stackTrace);
    problem ??= e;
  }
  // Read first: taking the dialog down cancels too.
  final cancelled = cancel.isCancelled || !dialog.isActive;
  if (dialog.isActive) navigator.removeRoute(dialog);
  if (cancelled) return false;
  if (messenger.mounted) {
    if (done == 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(_problemText(l10n, problem)),
          backgroundColor: errorColor,
        ),
      );
    } else if (done < items.length) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.media_overlayExport_done(done, items.length - done),
          ),
        ),
      );
    }
  }
  return done > 0;
}

/// Whether a video from [store] is put together on the browser's disk first.
bool _stagesVideos(MediaObjectStore? store) =>
    store is RangeReadStore && store is! NamedLinkStore;

String _problemText(AppLocalizations l10n, Object? problem) =>
    switch (problem) {
      null => l10n.media_photoViewer_cannotShare,
      BrowserDownloadException(problem: BrowserDownloadProblem.noStorage) =>
        l10n.media_share_browserNoStorage,
      BrowserDownloadException(problem: BrowserDownloadProblem.noRoom) =>
        l10n.media_share_browserNoRoom,
      _ => l10n.media_photoViewer_failedToShare('$problem'),
    };

/// One share, item by item.
class _BrowserShare {
  _BrowserShare(
    this.ref, {
    required this.store,
    required this.downloads,
    required this.cancel,
    required this.progress,
    required this.stagedVideos,
  });

  final WidgetRef ref;
  final MediaObjectStore? store;
  final BrowserDownloads downloads;
  final ColorEncodeCancel cancel;
  final ValueNotifier<VideoShareProgress?> progress;

  /// How many videos will be staged, for "2 of 3".
  final int stagedVideos;
  int _staged = 0;

  /// Hands [item] over as a file. False when it cannot be had here, or the
  /// diver cancelled.
  Future<bool> download(MediaItem item) async {
    if (item.isVideo) return _video(item);
    if (item.mediaType == MediaType.photo && mayNeedCorrection(ref, item)) {
      if (await _correctedPhoto(item)) return true;
    }
    return _original(item);
  }

  Future<bool> _correctedPhoto(MediaItem item) async {
    for (final source in [
      // A photo service's full size, where the page can read it.
      if (item.sourceType == MediaSourceType.serviceConnector)
        exportBytesProvider(item),
      // What the viewer draws: always a format a browser reads.
      mediaBytesProvider(item),
    ]) {
      final bytes = (await ref.read(source.future)).bytes;
      if (bytes == null) continue;
      final copy = await correctedShareCopy(
        ref,
        item,
        bytes,
        mime: isJpegBytes(bytes) ? 'image/jpeg' : null,
      );
      if (copy == null) continue;
      return _save(copy.bytes, fileName: copy.filename, mimeType: 'image/jpeg');
    }
    return false;
  }

  /// Saves [bytes], unless the share was cancelled while they were on their
  /// way.
  Future<bool> _save(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
  }) async {
    if (cancel.isCancelled) return false;
    await downloads.saveBytes(bytes, fileName: fileName, mimeType: mimeType);
    return true;
  }

  /// The bytes of [version], checked like the viewer checks an original
  /// before it shows it: an upload cut short must not go out as the file.
  Future<Uint8List> _storedBytes(
    MediaObjectStore store,
    ShareVersion version,
  ) async {
    final bytes = await store.getBytes(version.key);
    final expected = version.sha256;
    if (expected != null &&
        '${Digest(await ComputeJobs.sha256(bytes))}' != expected) {
      throw const MediaStoreException(
        'the stored file is damaged',
        kind: MediaStoreErrorKind.fatal,
      );
    }
    return bytes;
  }

  /// A photo or document as it is: from the store, or what the page can
  /// show of one that is in none (a photo service's).
  Future<bool> _original(MediaItem item) async {
    final store = this.store;
    if (store != null && item.sourceType != MediaSourceType.serviceConnector) {
      final version = await findShareVersion(item, store);
      if (version != null) {
        return _save(
          await _storedBytes(store, version),
          fileName: version.fileName,
          mimeType: version.mimeType,
        );
      }
    }
    final source = item.sourceType == MediaSourceType.serviceConnector
        ? exportBytesProvider(item)
        : mediaBytesProvider(item);
    final bytes = (await ref.read(source.future)).bytes;
    if (bytes == null) return false;
    final named = namedForShareBytes(item, bytes);
    return _save(
      bytes,
      fileName: named.shareFilename,
      mimeType: named.shareMimeType,
    );
  }

  Future<bool> _video(MediaItem item) async {
    final store = this.store;
    // The page has only the poster frame of a photo service's video.
    if (store == null || isConnectorVideo(item)) return false;
    final staged = _stagesVideos(store);
    if (staged) _report(++_staged);
    final version = await findShareVersion(item, store);
    if (version == null) return false;
    if (store case final NamedLinkStore links) {
      final link = await links.namedLink(
        version.key,
        fileName: version.fileName,
      );
      if (cancel.isCancelled) return false;
      await downloads.followLink(link);
      return true;
    }
    if (store case final RangeReadStore ranges) {
      return _stagedVideo(ranges, version, index: _staged);
    }
    return false;
  }

  Future<bool> _stagedVideo(
    RangeReadStore ranges,
    ShareVersion version, {
    required int index,
  }) async {
    final stage = await downloads.stage(sizeBytes: version.sizeBytes ?? 0);
    final copied = await copyToStage(
      ranges,
      version,
      stage,
      cancel: cancel,
      onProgress: (fraction) => _report(index, fraction),
    );
    if (!copied) return false;
    try {
      await stage.save(fileName: version.fileName, mimeType: version.mimeType);
    } on Object {
      await stage.discard();
      rethrow;
    }
    return true;
  }

  void _report(int index, [double? fraction]) {
    progress.value = VideoShareProgress(
      index: index,
      total: stagedVideos,
      fraction: fraction,
    );
  }
}

/// A spinner until [progress] has a video to tell of, then the "Preparing
/// video" dialog with its Cancel.
class _BrowserShareDialog extends ConsumerStatefulWidget {
  const _BrowserShareDialog(
    this.progress, {
    required this.onReady,
    required this.onCancel,
  });

  final ValueNotifier<VideoShareProgress?> progress;

  /// Given the dialog's own ref, good for as long as it is up.
  final ValueChanged<WidgetRef> onReady;
  final VoidCallback onCancel;

  @override
  ConsumerState<_BrowserShareDialog> createState() =>
      _BrowserShareDialogState();
}

class _BrowserShareDialogState extends ConsumerState<_BrowserShareDialog> {
  /// [_BrowserShareDialog.progress] once it has a value.
  ValueNotifier<VideoShareProgress>? _video;

  @override
  void initState() {
    super.initState();
    // Already set when the store was at hand before the dialog's first frame.
    if (widget.progress.value case final value?) _video = ValueNotifier(value);
    widget.progress.addListener(_onProgress);
    widget.onReady(ref);
  }

  void _onProgress() {
    final value = widget.progress.value;
    if (value == null) return;
    final video = _video;
    if (video == null) {
      setState(() => _video = ValueNotifier(value));
    } else {
      video.value = value;
    }
  }

  @override
  void dispose() {
    widget.progress.removeListener(_onProgress);
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    // The browser's Back must not close the dialog and leave the download
    // running unseen; the video dialog turns it into Cancel.
    return PopScope(
      canPop: false,
      child: video == null
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : VideoShareProgressDialog(
              progress: video,
              onCancel: widget.onCancel,
            ),
    );
  }
}
