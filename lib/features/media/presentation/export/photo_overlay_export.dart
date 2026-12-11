import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/data/services/corrected_photo_encoder.dart';
import 'package:submersion/features/media/data/services/media_share_temp_file.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/helpers/share_color_matrix.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';

/// The exported copy's name: the original's with `-overlay` added.
String overlayExportName(MediaItem item, String extension) =>
    '${p.basenameWithoutExtension(item.shareFilename)}-overlay$extension';

/// A copy of the photo [item] with its colour correction and the overlay
/// [choices] ask for drawn in (issue #5143), written to its share folder.
/// Null when the photo cannot be read or encoded. The original is never
/// touched.
Future<XFile?> exportPhotoWithOverlays(
  WidgetRef ref,
  MediaItem item,
  OverlayExportChoices choices, {
  required OverlaySources sources,
  required Locale locale,
  required ThemeData theme,
}) async {
  final filename = overlayExportName(item, '.jpg');
  Future<CorrectedPhoto?> encode(ResolvedAssetResult resolved) async {
    final bytes = resolved.bytes;
    if (resolved.isUnavailable || bytes == null) return null;
    return encodeCorrectedPhoto(
      bytes: bytes,
      matrix: await shareColorMatrixFor(ref, item, bytes),
      filename: filename,
      mime: item.shareMimeType,
      overlay: (width, height) => _overlayFor(
        sources,
        choices,
        Size(width.toDouble(), height.toDouble()),
        locale: locale,
        theme: theme,
      ),
    );
  }

  // A connector's original may be a format the encoder cannot read (a
  // RAW): its rendition is the fallback.
  final encoded =
      await encode(await ref.read(exportBytesProvider(item).future)) ??
      (item.sourceType == MediaSourceType.serviceConnector
          ? await encode(await ref.read(mediaBytesProvider(item).future))
          : null);
  if (encoded == null) return null;
  final file = await writeShareTempFile(
    item,
    encoded.bytes,
    filename: filename,
  );
  return XFile(file.path, mimeType: 'image/jpeg', name: filename);
}

/// The overlay's images for a photo [size] pixels upright, decoded for the
/// encoder's isolate. Drawn into a scratch folder that is gone afterwards.
Future<List<PhotoOverlaySprite>> _overlayFor(
  OverlaySources sources,
  OverlayExportChoices choices,
  Size size, {
  required Locale locale,
  required ThemeData theme,
}) async {
  final dir = await Directory.systemTemp.createTemp('overlay_photo');
  try {
    final built = await buildOverlayTimeline(
      sources,
      choices,
      outputSize: size,
      clipMs: 0,
      spriteDir: dir,
      locale: locale,
      theme: theme,
    );
    final byId = {for (final s in built.timeline.sprites) s.id: s};
    final out = <PhotoOverlaySprite>[];
    for (final placement in built.timeline.placements) {
      final sprite = byId[placement.spriteId];
      if (sprite == null) continue;
      final codec = await ui.instantiateImageCodec(
        await File(sprite.path).readAsBytes(),
      );
      final frame = await codec.getNextFrame();
      // rawRgba is premultiplied, as the blend expects.
      final data = await frame.image.toByteData();
      frame.image.dispose();
      codec.dispose();
      if (data == null) continue;
      final rect = placement.rectAt(0);
      out.add(
        PhotoOverlaySprite(
          rgba: data.buffer.asUint8List(),
          width: sprite.width,
          height: sprite.height,
          left: rect.left,
          top: rect.top,
          drawWidth: rect.width,
          drawHeight: rect.height,
        ),
      );
    }
    return out;
  } finally {
    await dir.delete(recursive: true);
  }
}
