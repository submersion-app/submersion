import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/media_share_temp_file.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_sources.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/export/photo_overlay_export.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/helpers/video_share_timeline.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

final _log = LoggerService.forClass(OverlayExportReady);

/// How preparing an export ended (issue #5143).
sealed class OverlayExportPreparation {
  const OverlayExportPreparation();
}

/// The exported copies, with how many items could not be exported here at
/// all ([skipped]: a Lightroom video, a video where there is no encoder, a
/// document) and how many failed on the way ([failed]).
final class OverlayExportReady extends OverlayExportPreparation {
  const OverlayExportReady({
    required this.files,
    required this.written,
    required this.failed,
    required this.skipped,
  });

  final List<XFile> files;

  /// The copies written, to delete if the export is abandoned.
  final List<File> written;
  final int failed;
  final int skipped;
}

/// The diver cancelled; every copy written was deleted.
final class OverlayExportCancelled extends OverlayExportPreparation {
  const OverlayExportCancelled();
}

/// The system stopped an encode (the app went into the background); every
/// copy written was deleted.
final class OverlayExportInterrupted extends OverlayExportPreparation {
  const OverlayExportInterrupted();
}

typedef PhotoOverlayExporter =
    Future<XFile?> Function(
      WidgetRef ref,
      MediaItem item,
      OverlayExportChoices choices, {
      required OverlaySources sources,
      required Locale locale,
      required ThemeData theme,
    });

/// Whether [item] can be exported with overlays here: photos always;
/// videos with a local file where this platform has an encoder.
bool canExportWithOverlays(MediaItem item, {required bool hasEncoder}) =>
    switch (item.mediaType) {
      MediaType.photo => true,
      MediaType.video =>
        hasEncoder && item.sourceType != MediaSourceType.serviceConnector,
      _ => false,
    };

/// The share key that never changes: what the viewer's colour shows when
/// nothing corrects a video.
final _identity = ColorTimeline([
  ColorTimelineKey(
    timeMs: 0,
    matrix: const [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0],
  ),
]);

/// Writes a copy of each of [items] with the overlay [choices] asks for
/// drawn in (issue #5143): photos composited here, videos re-encoded with
/// their colour correction and the overlay. Items that cannot be exported
/// are counted as skipped; one that fails is counted and the rest carry on.
/// [cancel] stops it ([OverlayExportCancelled]); a failure or a stop the
/// diver did not ask for during an encode in which the app went into the
/// background is [OverlayExportInterrupted].
Future<OverlayExportPreparation> prepareOverlayExport(
  WidgetRef ref,
  List<MediaItem> items,
  OverlayExportChoices choices, {
  required AppLocalizations l10n,
  required Locale locale,
  required ThemeData theme,
  required void Function(VideoShareProgress progress) onProgress,
  required ColorEncodeCancel cancel,
  int Function()? backgroundEntries,
  OverlaySourcesReader? readSources,
  PhotoOverlayExporter exportPhoto = exportPhotoWithOverlays,
}) async {
  final enrichedDives = <String>{};
  final read =
      readSources ??
      (ref, item, l10n) =>
          readOverlaySources(ref, item, l10n, enrichedDives: enrichedDives);
  final encoder = ref.read(colorEncoderProvider);
  final exportable = [
    for (final item in items)
      if (canExportWithOverlays(item, hasEncoder: encoder != null)) item,
  ];
  final skipped = items.length - exportable.length;
  final total = exportable.where((i) => i.isVideo).length;
  final files = <XFile>[];
  final written = <File>[];
  var failed = 0;
  var index = 0;

  Future<OverlayExportPreparation> abandon(
    OverlayExportPreparation outcome,
  ) async {
    await deleteShareCopies(written);
    return outcome;
  }

  for (final item in exportable) {
    if (cancel.isCancelled) return abandon(const OverlayExportCancelled());
    try {
      final sources = await read(ref, item, l10n);
      if (!item.isVideo) {
        final file = await exportPhoto(
          ref,
          item,
          choices,
          sources: sources,
          locale: locale,
          theme: theme,
        );
        if (file == null) {
          failed++;
        } else {
          files.add(file);
          written.add(File(file.path));
        }
        continue;
      }

      index++;
      final current = index;
      onProgress(VideoShareProgress(index: current, total: total));
      final path = await ref.read(resolvedFilePathProvider(item).future);
      final bookmarkRef = item.bookmarkRef;
      if (path == null && (bookmarkRef == null || bookmarkRef.isEmpty)) {
        failed++;
        continue;
      }
      final colour =
          await videoShareTimelineFor(ref, item, path: path) ?? _identity;
      final filename = overlayExportName(item, '.mp4');
      final output = await shareTempFileFor(item, filename: filename);
      final sprites = Directory(p.join(output.parent.path, 'overlay_sprites'));
      final backgroundBefore = backgroundEntries?.call() ?? 0;
      try {
        await sprites.create(recursive: true);
        final opened = await ref.read(videoFileAccessProvider)<bool>(
          path: path,
          bookmarkRef: bookmarkRef,
          read: (source) async {
            final file = File(source);
            final display = await readMp4DisplaySize(file);
            if (display == null) {
              throw const TranscodeException('the video has no frame size');
            }
            final clipMs =
                await readMp4DurationMs(file) ??
                (item.durationSeconds ?? 0) * 1000;
            // Without a length the overlay would cover one second only.
            if (clipMs <= 0) {
              throw const TranscodeException("the video's length is unknown");
            }
            final size = scaledOutputSize(
              width: display.width,
              height: display.height,
              shortSide: choices.resolution.shortSide,
            );
            // Drawing the overlay is the first fifth of an item's bar.
            final built = await buildOverlayTimeline(
              sources,
              choices,
              outputSize: Size(size.width.toDouble(), size.height.toDouble()),
              clipMs: clipMs,
              spriteDir: sprites,
              locale: locale,
              theme: theme,
              cancel: cancel,
              onProgress: (f) => onProgress(
                VideoShareProgress(
                  index: current,
                  total: total,
                  fraction: f * 0.2,
                ),
              ),
            );
            await encoder!.encodeWithColor(
              source: file,
              output: output,
              timeline: colour,
              cancel: cancel,
              overlay: built.timeline,
              outputShortSide: choices.resolution.shortSide,
              onProgress: (f) => onProgress(
                VideoShareProgress(
                  index: current,
                  total: total,
                  fraction: 0.2 + f * 0.8,
                ),
              ),
            );
            return true;
          },
        );
        if (opened == null) {
          failed++;
          continue;
        }
        written.add(output);
        files.add(XFile(output.path, mimeType: 'video/mp4', name: filename));
      } on TranscodeCancelledException {
        await deleteShareCopies([output]);
        return await abandon(
          cancel.isCancelled
              ? const OverlayExportCancelled()
              : const OverlayExportInterrupted(),
        );
      } on Object catch (e, stackTrace) {
        await deleteShareCopies([output]);
        if ((backgroundEntries?.call() ?? 0) != backgroundBefore) {
          return await abandon(const OverlayExportInterrupted());
        }
        _log.warning(
          'Exporting a video with overlays failed',
          error: e,
          stackTrace: stackTrace,
        );
        failed++;
      } finally {
        if (await sprites.exists()) await sprites.delete(recursive: true);
      }
    } on Object catch (e, stackTrace) {
      _log.warning(
        'Exporting an item with overlays failed',
        error: e,
        stackTrace: stackTrace,
      );
      failed++;
    }
  }
  if (cancel.isCancelled) return abandon(const OverlayExportCancelled());
  return OverlayExportReady(
    files: files,
    written: written,
    failed: failed,
    skipped: skipped,
  );
}
