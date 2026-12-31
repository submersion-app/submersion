import 'package:flutter/foundation.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/local_day_changes.dart';
import 'package:submersion/features/dashboard/domain/home_outings.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/outing_cover_repository.dart';
import 'package:submersion/features/media/domain/cover_ranking.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/outing_cover_providers.dart';

/// An outing on Home with its cover, or none when it has no photo or video.
/// [nextCovers] are what to show, in turn, when [cover] cannot be drawn.
@immutable
class HomeOuting {
  final Outing outing;
  final MediaItem? cover;
  final List<MediaItem> nextCovers;

  const HomeOuting({
    required this.outing,
    this.cover,
    this.nextCovers = const [],
  });
}

/// How many of the newest dives Home reads to find its outings.
const _readLimit = 300;

final _log = LoggerService.forClass(HomeOuting);

/// The diver's recent outings for the Home Recent outings panel
/// (issue #4898), newest first, each with its chosen cover.
///
/// Reads the repositories directly with the current diver and no filter, as
/// every Home provider does, and rebuilds when a dive, trip, site, sighting
/// or media item changes and when the local day turns.
final homeRecentOutingsProvider = FutureProvider<List<HomeOuting>>((ref) async {
  final insights = ref.watch(insightsRepositoryProvider);
  final media = ref.watch(mediaRepositoryProvider);
  final coverRepository = ref.watch(outingCoverRepositoryProvider);
  final tripCoverRepository = ref.watch(coverPhotoRepositoryProvider);
  ref.invalidateSelfWhen(insights.watchOutingChanges());
  ref.invalidateSelfWhen(media.watchMediaChanges());
  ref.invalidateSelfWhen(localDayChanges());
  final diverId = ref.watch(currentDiverIdProvider);

  // One row past the limit says whether older dives exist at all: exactly
  // [_readLimit] dives is the whole log, not a cut one.
  final read = await insights.getOutingDives(
    diverId: diverId,
    limit: _readLimit + 1,
  );
  final cut = read.length > _readLimit;
  final window = read.take(_readLimit).toList();
  // A trip the read cut through is read whole, so its card counts every
  // dive; only a trip-less outing at the cut can still be incomplete.
  final dives = cut
      ? {
          for (final d in [
            ...window,
            ...await insights.getOutingDivesForTrips(
              {for (final d in window) ?d.tripId}.toList(),
              diverId: diverId,
            ),
          ])
            d.id: d,
        }.values.toList()
      : window;
  final outings = groupOutings(dives, cutAt: cut ? window.last.dateTime : null);
  final covers = await _coversFor(
    coverRepository,
    tripCoverRepository,
    outings,
    viewerId: diverId,
  );
  return [
    for (var i = 0; i < outings.length; i++)
      HomeOuting(
        outing: outings[i],
        cover: covers[i].firstOrNull,
        nextCovers: covers[i].skip(1).toList(),
      ),
  ];
});

/// What each outing shows, in order: its cover, then what to try when that
/// cannot be drawn. A failed cover read leaves every outing without one
/// rather than taking the panel down: each still has its skyline.
///
/// A trip shows what its own page does (issue #6062), whatever the Automatic
/// trip photo setting says: Home has always picked a photo.
Future<List<List<MediaItem>>> _coversFor(
  OutingCoverRepository covers,
  CoverPhotoRepository tripCovers,
  List<Outing> outings, {
  required String? viewerId,
}) async {
  try {
    final picked = await _pickedCovers(covers, [
      for (final outing in outings)
        if (outing.tripId == null) outing,
    ]);
    return [
      for (final outing in outings)
        if (outing.tripId case final tripId?)
          await tripCovers.tripCovers(tripId, viewerId: viewerId)
        else
          [?picked[outing]],
    ];
  } catch (e, stackTrace) {
    _log.error(
      'Failed to read outing covers',
      error: e,
      stackTrace: stackTrace,
    );
    return List.filled(outings.length, const []);
  }
}

/// The best photo of each trip-less outing's dives, read for all of them at
/// once.
Future<Map<Outing, MediaItem>> _pickedCovers(
  OutingCoverRepository covers,
  List<Outing> outings,
) async {
  final outingOf = {
    for (final outing in outings)
      for (final id in outing.diveIds) id: outing,
  };
  final byOuting = <Outing, List<CoverCandidate>>{};
  for (final c in await covers.getCoverCandidates(outingOf.keys.toList())) {
    if (outingOf[c.diveId] case final outing?) {
      (byOuting[outing] ??= []).add(c);
    }
  }
  final chosen = {
    for (final MapEntry(:key, :value) in byOuting.entries)
      key: rankCovers(value).first.mediaId,
  };
  final items = {
    for (final item in await covers.getMediaByIds(chosen.values.toList()))
      item.id: item,
  };
  return {
    for (final MapEntry(:key, :value) in chosen.entries) key: ?items[value],
  };
}
