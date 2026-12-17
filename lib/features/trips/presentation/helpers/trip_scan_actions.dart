import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/widgets/scan_results_dialog.dart';
import 'package:submersion/features/trips/domain/entities/dive_candidate.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/dive_assignment_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('tripScanActions');

/// Dismisses a non-dismissible loading dialog exactly once, via a navigator
/// captured before the first await. This survives the initiating widget being
/// disposed mid-scan (when `context.mounted` is false), which would otherwise
/// leave the modal progress overlay stuck on the root navigator.
class _LoadingDialog {
  final NavigatorState _navigator;
  bool _open = true;

  _LoadingDialog(this._navigator);

  void dismiss() {
    if (_open && _navigator.canPop()) {
      _navigator.pop();
      _open = false;
    }
  }
}

/// What the diver chose in a trip Scan: photos for each dive, photos for
/// the trip itself, and stored trip photos to move to a dive (issue #1746).
class TripPhotoChoice {
  const TripPhotoChoice({
    this.toDives = const {},
    this.toTrip = const [],
    this.moves = const {},
    this.linked = const [],
  });

  final Map<Dive, List<AssetInfo>> toDives;
  final List<AssetInfo> toTrip;

  /// The stored trip photos to move, each with its dive.
  final Map<MediaItem, Dive> moves;

  /// The trip's media as the Scan read it, to deduplicate against.
  final List<MediaItem> linked;

  bool get isEmpty => toDives.isEmpty && toTrip.isEmpty && moves.isEmpty;
}

/// The gallery's photos taken during [trip], found for [dives] (read once
/// the loading dialog shows), less those stored on it or in [alsoLinked]
/// (a sitting's held photos), and confirmed by the diver: the photos chosen
/// for each dive and for the trip itself, and the stored trip photos to
/// move to a dive, or null when there is nothing to take (said why). A trip
/// with no dives still scans: every photo is off the dives (issue #1746).
/// The trip page's sitting holds what is chosen (issue #4527,
/// trip_scan_in_sitting.dart).
Future<TripPhotoChoice?> chooseTripPhotos(
  BuildContext context,
  WidgetRef ref, {
  required Trip trip,
  required Future<List<Dive>> Function() dives,
  List<MediaItem> alsoLinked = const [],
}) async {
  // Photos are found in the trip's dates: a trip with none has none to
  // find (issue #5287).
  final tripStart = trip.startDate, tripEnd = trip.endDate;
  if (tripStart == null || tripEnd == null) return null;
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final loading = _LoadingDialog(Navigator.of(context, rootNavigator: true));
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    // canPop:false so a system back can't pop this dialog (barrierDismissible
    // only blocks barrier taps); otherwise a later dismiss() could pop the
    // underlying page instead.
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );

  try {
    final found = await dives();

    // From the repository, not mediaForTripProvider: nothing on the trip page
    // watches that provider, so it could dispose mid-read.
    final linked = await ref
        .read(tripMediaRepositoryProvider)
        .getMediaForTrip(
          trip.id,
          diverId: await ref.read(validatedCurrentDiverIdProvider.future),
        );

    final photoPickerService = ref.read(photoPickerServiceProvider);
    final result = await TripMediaScanner.scanGalleryForTrip(
      dives: found,
      tripStartDate: tripStart,
      tripEndDate: tripEnd,
      linked: [...linked, ...alsoLinked],
      linkedGalleryAssets: ref.read(linkedGalleryAssetsProvider),
      photoPickerService: photoPickerService,
    );

    loading.dismiss(); // Dismiss loading before any further UI.

    if (result == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trips_detail_scan_accessDenied)),
      );
      return null;
    }

    // A photo the sitting holds has no stored row to move, and one stored
    // with no capture time has only its import time to place it by.
    final undated = await ref.read(tripMediaRepositoryProvider).undatedMediaIds(
      [
        for (final m in linked)
          if (m.diveId == null && m.tripId != null) m.id,
      ],
    );
    if (!context.mounted) return null;
    final dialogResult = await showScanResultsDialog(
      context: context,
      scanResult: withStoredMovesOnly(
        result,
        storedMovableIds(stored: linked, held: alsoLinked, undated: undated),
      ),
    );

    if (dialogResult.confirmed != true) return null;
    final byId = {for (final m in linked) m.id: m};
    return TripPhotoChoice(
      toDives: dialogResult.selectedPhotos,
      toTrip: dialogResult.tripPhotos,
      moves: {
        for (final e in dialogResult.moves.entries) ?byId[e.key]: e.value,
      },
      linked: linked,
    );
  } catch (e, stackTrace) {
    _log.error(
      'Failed to scan for trip photos',
      error: e,
      stackTrace: stackTrace,
    );
    loading.dismiss();
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.trips_detail_scan_errorScanning)),
    );
    return null;
  }
}

/// The ids of the [stored] trip photos the Scan may offer to move: not
/// those [undated] (no capture time), and not those [held] already holds,
/// whose move an earlier Scan in the sitting took (issue #1746).
Set<String> storedMovableIds({
  required List<MediaItem> stored,
  required List<MediaItem> held,
  required Set<String> undated,
}) {
  final heldIds = {for (final m in held) m.id};
  return {
    for (final m in stored)
      if (!undated.contains(m.id) && !heldIds.contains(m.id)) m.id,
  };
}

/// [result] with only the moves of [storedIds]: stored trip photos with a
/// capture time. A photo a sitting holds from an earlier Scan has no stored
/// row to move, and one stored with no capture time has only its import
/// time to match a dive by (issue #1746). A dive left with none is dropped.
ScanResult withStoredMovesOnly(ScanResult result, Set<String> storedIds) =>
    ScanResult(
      matchedByDive: result.matchedByDive,
      unmatched: result.unmatched,
      alreadyLinkedCount: result.alreadyLinkedCount,
      tripHasDives: result.tripHasDives,
      movable: {
        for (final MapEntry(key: dive, value: items) in result.movable.entries)
          if (items.where((m) => storedIds.contains(m.id)).toList()
              case final stored when stored.isNotEmpty)
            dive: stored,
      },
    );

/// The dives of the active diver in [startDate] to [endDate] that are not
/// on trip [tripId] (nor in [exclude]), offered for the diver to choose:
/// the candidates and the ids chosen, or null when there is nothing to take
/// (said why). The trip page's sitting holds what is chosen (issue #4527,
/// trip_scan_in_sitting.dart).
Future<({List<DiveCandidate> candidates, List<String> selectedIds})?>
chooseTripDives(
  BuildContext context,
  WidgetRef ref, {
  required String tripId,
  required DateTime startDate,
  required DateTime endDate,
  Set<String> exclude = const {},
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final activeDiverId = ref.read(currentDiverIdProvider);
  if (activeDiverId == null) {
    // Both the hero CTA and the overflow item can reach this action; without a
    // diver there's nothing to scan, so tell the user instead of returning
    // silently (an unresponsive-looking tap).
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.trips_diveScan_noDiver)),
    );
    return null;
  }

  final loading = _LoadingDialog(Navigator.of(context, rootNavigator: true));
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );

  try {
    final candidates = [
      for (final c
          in await ref
              .read(tripRepositoryProvider)
              .findCandidateDivesForTrip(
                tripId: tripId,
                startDate: startDate,
                endDate: endDate,
                diverId: activeDiverId,
              ))
        if (!exclude.contains(c.dive.id)) c,
    ];

    loading.dismiss(); // Dismiss loading before any further UI.

    if (candidates.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.trips_diveScan_noMatches)),
      );
      return null;
    }

    if (!context.mounted) return null;
    final selectedIds = await showDiveAssignmentDialog(
      context: context,
      candidates: candidates,
    );
    if (selectedIds == null || selectedIds.isEmpty) return null;
    return (candidates: candidates, selectedIds: selectedIds);
  } catch (e, stackTrace) {
    _log.error(
      'Failed to scan for trip dives',
      error: e,
      stackTrace: stackTrace,
    );
    loading.dismiss();
    messenger.showSnackBar(SnackBar(content: Text(l10n.trips_diveScan_error)));
    return null;
  }
}
