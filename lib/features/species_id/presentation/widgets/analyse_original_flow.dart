import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/video_version_rules.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';
import 'package:submersion/features/species_id/domain/services/analyse_choices.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/original_scan_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Has either version of a server video analysed (issue #6158), for the
/// labels menu and the notice about an original. Reads through the
/// container rather than a widget, as the toolbar can be gone before an
/// answer comes.
class VersionScans {
  VersionScans.of(BuildContext context, this.item, this.location)
    : _container = ProviderScope.containerOf(context, listen: false);

  final ProviderContainer _container;
  final MediaItem item;
  final GeoPoint? location;

  /// Where the original asked for has got to; null when none was.
  OriginalScanState? get original => mayHaveVersions(item)
      ? _container.read(originalScanLaneProvider)[item.id]
      : null;

  /// The analyse items for the menu, its video being analysed ([busy]) or
  /// not; [canAnalyse] is whether anything here can.
  Future<AnalyseChoices> choices({
    required bool canAnalyse,
    required bool busy,
  }) async {
    final sizes = await _sizes();
    final here =
        sizes != null &&
        await _container.read(originalHereProvider(item).future);
    return analyseChoices(
      offersChoice: sizes?.offersChoice ?? false,
      originalByDefault: _container.read(scanAtOriginalProvider),
      actionEnabled: canAnalyse,
      busy: busy,
      scanningOriginal: _container
          .read(mediaIdentificationServiceProvider)
          .scansOriginal(item.id),
      original: original,
      originalBytes: sizes?.original,
      originalHere: here,
    );
  }

  /// How long the menu waits for the sizes: enough to read known ones back,
  /// too short to notice.
  static const _sizesWait = Duration(milliseconds: 150);

  /// The sizes, asked for when the video came on screen. A server slow to
  /// answer still has both versions: only their sizes are not known.
  Future<VideoVersionSizes?> _sizes() async {
    if (!mayHaveVersions(item)) return null;
    final provider = videoVersionSizesProvider(item);
    final held = _container.listen(provider, (_, _) {});
    try {
      return await _container
          .read(provider.future)
          .timeout(_sizesWait, onTimeout: () => const VideoVersionSizes());
    } on Object {
      return null;
    } finally {
      held.close();
    }
  }

  /// Whether to ask before the default downloads an original of this item.
  Future<bool> asksFirst({required bool originalHere}) async =>
      !originalHere &&
      asksBeforeScanningOriginal(
        byDefault: true,
        network: await _container.read(networkKindProvider)(),
      );

  Future<bool> get originalHere =>
      _container.read(originalHereProvider(item).future);

  Future<void> scanOriginal({required bool again}) => _container
      .read(originalScanLaneProvider.notifier)
      .ask(item, location: location, again: again);

  /// The smaller copy picked by name, whatever the player holds.
  Future<void> scanSmaller({required bool again}) {
    forgetOriginal();
    return _container
        .read(mediaIdentificationServiceProvider)
        .request(
          item,
          location: location,
          byHand: true,
          fresh: again,
          resolveVideo: _container.read(smallerCopyReaderProvider),
        );
  }

  /// Whether the player is downloading the original of this video to play
  /// it, and so holds no file to scan yet.
  bool get playerDownloads =>
      hasPlayableOriginal(item) &&
      _container
          .read(networkVideoCacheProvider)
          .isDownloading(networkVideoUrl(item, original: true)!);

  /// Ends the original on its way, and has the scan it stopped go on while
  /// its video is still [onScreen]: as an opening asks, not the diver.
  void stopOriginal({required bool onScreen}) {
    forgetOriginal();
    if (!onScreen) return;
    unawaited(
      _container
          .read(mediaIdentificationServiceProvider)
          .request(item, location: location),
    );
  }

  /// Ends the original on its way, or dismisses its failure.
  void forgetOriginal() {
    if (original == null) return;
    _container.read(originalScanLaneProvider.notifier).stop(item.id);
  }

  /// Whether analysing it starts over: it has nothing left to do.
  Future<bool> get analysed async {
    final provider = mediaAnalysisStatusProvider(
      AnalysisTarget(item, location),
    );
    // Held while it answers: the toolbar that shows it is hidden while the
    // video plays, and let go part way it has no answer.
    final held = _container.listen(provider, (_, _) {});
    try {
      final status = await _container.read(provider.future);
      return status.state == MediaAnalysisState.analysed;
    } on Object {
      return false;
    } finally {
      held.close();
    }
  }
}

/// Asks before the original of a video is downloaded because of the
/// default alone, off Wi-Fi: the version to analyse, or null for neither.
Future<VideoVersion?> confirmOriginalScan(
  BuildContext context, {
  required int? bytes,
}) => showDialog<VideoVersion>(
  context: context,
  builder: (context) {
    final l10n = context.l10n;
    void answer(VideoVersion? version) => Navigator.of(context).pop(version);
    return AlertDialog(
      key: const ValueKey('confirm_original_scan'),
      scrollable: true,
      title: Text(l10n.media_labels_originalConfirmTitle),
      content: Text(
        bytes == null
            ? l10n.media_labels_originalConfirmBodyNoSize
            : l10n.media_labels_originalConfirmBody(formatBytes(bytes)),
      ),
      actions: [
        TextButton(
          onPressed: () => answer(null),
          child: Text(l10n.common_action_cancel),
        ),
        TextButton(
          onPressed: () => answer(VideoVersion.smaller),
          child: Text(l10n.media_labels_analyseSmaller),
        ),
        FilledButton(
          onPressed: () => answer(VideoVersion.original),
          child: Text(l10n.media_labels_analyseOriginal),
        ),
      ],
    );
  },
);

/// Says that the original of [item], on screen now, could not be
/// downloaded, or, when [unreadable], decoded, and offers its smaller copy
/// instead.
void showOriginalFailedNotice(
  BuildContext context,
  MediaItem item,
  GeoPoint? location, {
  required bool unreadable,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final l10n = context.l10n;
  final scans = VersionScans.of(context, item, location);
  messenger.showSnackBar(
    SnackBar(
      key: const ValueKey('labels_original_failed'),
      // Brief, action or not: it must never sit over the next page.
      persist: false,
      content: Text(
        unreadable
            ? l10n.media_labels_originalUnreadable
            : l10n.media_labels_originalFailed,
      ),
      action: SnackBarAction(
        label: l10n.media_labels_analyseSmaller,
        onPressed: () => unawaited(
          scans.analysed.then((again) => scans.scanSmaller(again: again)),
        ),
      ),
    ),
  );
}
