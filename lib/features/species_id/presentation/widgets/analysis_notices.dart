import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/services/labels_menu_model.dart';
import 'package:submersion/features/species_id/domain/services/naming_levels.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/analyse_original_flow.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Whether a scan of [item] reads a video downloaded for it: one on a
/// photo service (a connector photo is read from the image the viewer
/// shows, and such a video reaches the labels only where it can be
/// downloaded), or a shared album's whose smaller copy was picked by name.
bool downloadsForScan(MediaItem item) =>
    item.isVideo &&
    (item.sourceType == MediaSourceType.serviceConnector ||
        mayHaveVersions(item));

/// What the diver is told of an analysis they asked for, while [item] is
/// still on screen ([showing]): what it found, once it has finished, when
/// that would draw no name (issue #4872), or that it could not be done.
/// Holds what it needs from the moment it is made, as the toolbar may be
/// gone by the time there is something to say.
class AnalysisNotices {
  AnalysisNotices.of(
    BuildContext context,
    MediaItem item,
    GeoPoint? location, {
    required bool Function() showing,
  }) : this._(
         context,
         ProviderScope.containerOf(context, listen: false),
         VersionScans.of(context, item, location),
         item: item,
         showing: showing,
       );

  AnalysisNotices._(
    BuildContext context,
    ProviderContainer container,
    this._scans, {
    required this.item,
    required this.showing,
  }) : _messenger = ScaffoldMessenger.maybeOf(context),
       _l10n = context.l10n,
       _service = container.read(mediaIdentificationServiceProvider),
       _repository = container.read(mediaIdentificationRepositoryProvider),
       _level = container.read(levelInForceProvider),
       _mode = container.read(labelModeNotifierProvider),
       _modes = container.read(labelModeNotifierProvider.notifier),
       _downloads = downloadsForScan(item)
           ? container.read(scanVideoDownloadsProvider)
           : null;

  final MediaItem item;
  final bool Function() showing;
  final VersionScans _scans;
  final ScaffoldMessengerState? _messenger;
  final AppLocalizations _l10n;
  final MediaIdentificationService _service;
  final MediaIdentificationRepository _repository;
  final LevelInForce? _level;
  final LabelMode _mode;
  final LabelModeNotifier _modes;

  /// What a scan of [item] is downloaded by; null for one scanned from a
  /// file here.
  final ScanVideoDownloads? _downloads;

  /// Runs [scan], which the diver asked for, and says how it ended.
  /// [original] is whether it reads the original of a video, whose failures
  /// are told apart (issue #6158).
  Future<void> follow(
    Future<void> Function() scan, {
    bool original = false,
  }) async {
    // Read as the request starts: an analysis stores long after.
    final before = _storedRun();
    await scan();
    await _tell(before: await before, original: original);
  }

  /// Says that the original of [item] could not be downloaded, or, when
  /// [unreadable], decoded, and offers its smaller copy instead.
  void originalFailed({required bool unreadable}) {
    _messenger?.showSnackBar(
      SnackBar(
        key: const ValueKey('labels_original_failed'),
        // Brief, action or not: it must never sit over the next page.
        persist: false,
        content: Text(
          unreadable
              ? _l10n.media_labels_originalUnreadable
              : _l10n.media_labels_originalFailed,
        ),
        action: SnackBarAction(
          label: _l10n.media_labels_analyseSmaller,
          onPressed: () => unawaited(
            _scans.analysed.then(
              (again) => follow(() => _scans.scanSmaller(again: again)),
            ),
          ),
        ),
      ),
    );
  }

  /// What is stored for [item] now, or null (none, or not read).
  Future<MediaIdentificationRun?> _storedRun() async {
    try {
      return await _repository.runFor(item.id);
    } on Object {
      return null;
    }
  }

  /// Never throws: a notice that cannot be worked out is left unsaid.
  /// What was found is said only when the Analyse changed what is stored
  /// since [before]: one that failed or was skipped leaves an earlier
  /// analysis, which is not this tap's to report.
  Future<void> _tell({
    required MediaIdentificationRun? before,
    required bool original,
  }) async {
    final messenger = _messenger;
    if (messenger == null || !showing()) return;
    try {
      final run = await _repository.runFor(item.id);
      // Nothing scanned because the video could not be downloaded: the
      // diver is told, or the Analyse would seem to do nothing. A scan from
      // the start stores its run before it reads the video, so a stored
      // run that scanned nothing is as good as none.
      if (!original &&
          (run == null || run == before || run.scanned.stretches.isEmpty) &&
          (_downloads?.failedLast(item.id) ?? false)) {
        // Brief as the notice below is: never over the next page.
        if (!showing()) return;
        messenger.showSnackBar(
          SnackBar(
            key: const ValueKey('labels_download_failed'),
            persist: false,
            content: Text(_l10n.media_labels_downloadFailed),
          ),
        );
        return;
      }
      // Never analysed (dropped, or unreadable), or a video left part way:
      // nothing to say of it, unless it read the original the player holds
      // and could not decode that. One asked for by name is said as the
      // download lane reports it.
      if (run == null ||
          run == before ||
          (item.mediaType == MediaType.video && !run.scanComplete)) {
        if (!original && _service.originalUnreadable(item.id) && showing()) {
          originalFailed(unreadable: true);
        }
        return;
      }
      final found = await identificationsAtLevel(_repository, item.id, _level);
      final notice = analysedNotice(found);
      if (notice == null || !showing()) return;
      messenger.showSnackBar(
        SnackBar(
          key: const ValueKey('labels_analysed_notice'),
          // Brief, action or not: it must never sit over the next page.
          persist: false,
          content: Text(switch (notice) {
            AnalysedNotice.nothingFound => _l10n.media_labels_statusFound(0),
            AnalysedNotice.noneNamed => _l10n.media_labels_foundNoneNamed(
              foundCount(found),
            ),
          }),
          // All life draws the unnamed ones already.
          action:
              notice == AnalysedNotice.noneNamed && _mode != LabelMode.allLife
              ? SnackBarAction(
                  label: _l10n.media_labels_showAllLife,
                  onPressed: () => unawaited(_modes.setMode(LabelMode.allLife)),
                )
              : null,
        ),
      );
    } on Object {
      // Left unsaid.
    }
  }
}
