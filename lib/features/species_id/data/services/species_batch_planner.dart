import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/media_location.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/run_media_resolvers.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';

/// Counts what Find species over many dives will do, without running the
/// models (issue #5127): which dives have something to do, how many photos
/// and videos it will look at, and how many of those it would download.
///
/// Works in chunks of [chunkSize] dives, so a logbook of thousands keeps
/// only one chunk's media in memory, and reports after each chunk, so the
/// confirmation fills in while it counts. Cancelling the stream stops it
/// after the chunk in progress.
class SpeciesBatchPlanner {
  SpeciesBatchPlanner({
    required Future<Map<String, List<MediaItem>>> Function(List<String> diveIds)
    mediaForDives,
    required Future<Map<String, DiveLocation>> Function(List<String> diveIds)
    placesOf,
    required Future<Set<String>> Function(
      List<MediaItem> items,
      GeoPoint? Function(MediaItem item) locationOf,
    )
    upToDate,
    required Future<Set<String>> Function(List<String> mediaIds)
    withOpenSuggestions,
    required bool Function() canApply,
    required Future<bool> Function(MediaItem item) libraryOriginalHere,
    Future<bool> Function(MediaItem item)? cachedHere,
    bool Function(String path)? fileExists,
    Future<Set<String>> Function(List<MediaItem> items)? diversNeeded,
    this.chunkSize = 250,
  }) : _mediaForDives = mediaForDives,
       _placesOf = placesOf,
       _upToDate = upToDate,
       _withOpenSuggestions = withOpenSuggestions,
       _canApply = canApply,
       _libraryOriginalHere = libraryOriginalHere,
       _cachedHere = cachedHere,
       _fileExists = fileExists,
       _diversNeeded = diversNeeded;

  final Future<Map<String, List<MediaItem>>> Function(List<String>)
  _mediaForDives;
  final Future<Map<String, DiveLocation>> Function(List<String>) _placesOf;
  final Future<Set<String>> Function(
    List<MediaItem>,
    GeoPoint? Function(MediaItem),
  )
  _upToDate;
  final Future<Set<String>> Function(List<String>) _withOpenSuggestions;
  final bool Function() _canApply;
  final Future<bool> Function(MediaItem) _libraryOriginalHere;
  final Future<bool> Function(MediaItem)? _cachedHere;
  final bool Function(String)? _fileExists;

  /// The items among those given that need finding divers (issue #5887);
  /// null where divers are not found.
  final Future<Set<String>> Function(List<MediaItem>)? _diversNeeded;
  final int chunkSize;

  /// The plan for [diveIds], growing chunk by chunk; the last one is whole.
  /// Always yields at least once.
  ///
  /// [countNotOnDevice] false leaves out what is not on this device, and so
  /// the photo library lookups that count it: for a caller that needs only
  /// what is to look at, such as Home's hint.
  ///
  /// [addedAfter] (epoch millis) counts as to look at only the media added
  /// since: Home's hint offers new photos and videos, not a dive's older
  /// ones that were never checked.
  ///
  /// [withDivers] counts an item whose species are found but whose divers
  /// are not as one to look at (issue #5887); Home's hint leaves them out,
  /// or the whole library would read as new once a diver model arrives.
  Stream<SpeciesBatchPlan> plan(
    List<String> diveIds, {
    bool countNotOnDevice = true,
    int? addedAfter,
    bool withDivers = true,
  }) async* {
    var plan = const SpeciesBatchPlan();
    if (diveIds.isEmpty) {
      yield plan;
      return;
    }
    // Asked once: the setting does not change while it counts.
    final canApply = _canApply();
    for (var start = 0; start < diveIds.length; start += chunkSize) {
      final end = start + chunkSize < diveIds.length
          ? start + chunkSize
          : diveIds.length;
      final chunk = diveIds.sublist(start, end);
      final counted = await _planChunk(
        chunk,
        canApply: canApply,
        countNotOnDevice: countNotOnDevice,
        addedAfter: addedAfter,
        withDivers: withDivers,
      );
      plan = SpeciesBatchPlan(
        dives: [...plan.dives, ...counted.dives],
        notOnDevice: plan.notOnDevice + counted.notOnDevice,
        divesAsked: end,
        recheckDives: [...plan.recheckDives, ...counted.recheckDives],
        recheckNotOnDevice:
            plan.recheckNotOnDevice + counted.recheckNotOnDevice,
      );
      yield plan;
    }
  }

  Future<SpeciesBatchPlan> _planChunk(
    List<String> chunk, {
    required bool canApply,
    required bool countNotOnDevice,
    int? addedAfter,
    bool withDivers = true,
  }) async {
    final byDive = await _mediaForDives(chunk);
    final looked = {
      for (final id in chunk)
        id: [
          for (final m in byDive[id] ?? const <MediaItem>[])
            if (m.mediaType == MediaType.photo ||
                m.mediaType == MediaType.video)
              m,
        ],
    };
    final withMedia = [
      for (final id in chunk)
        if (looked[id]!.isNotEmpty) id,
    ];
    if (withMedia.isEmpty) return const SpeciesBatchPlan();

    final places = await _placesOf(withMedia);
    final diveOf = {
      for (final id in withMedia)
        for (final m in looked[id]!) m.id: id,
    };
    final all = [for (final id in withMedia) ...looked[id]!];
    final current = await _upToDate(all, (m) {
      final place = places[diveOf[m.id]];
      return mediaLocation(
        m,
        siteLocation: place?.site,
        entryLocation: place?.entry,
      );
    });
    // Of those, the ones whose divers are still to be found (issue #5887).
    final divers = withDivers && _diversNeeded != null
        ? await _diversNeeded([
            for (final m in all)
              if (current.contains(m.id)) m,
          ])
        : const <String>{};
    bool hasWork(MediaItem m) =>
        !current.contains(m.id) || divers.contains(m.id);
    // Only an up to date dive needs this: one with work runs anyway.
    final open = canApply
        ? await _withOpenSuggestions([
            for (final m in all)
              if (current.contains(m.id)) m.id,
          ])
        : const <String>{};

    final dives = <PlannedDive>[];
    for (final id in withMedia) {
      final items = looked[id]!;
      bool isNew(MediaItem m) =>
          addedAfter == null || m.createdAt.millisecondsSinceEpoch > addedAfter;
      final toLookAt = items.where((m) => hasWork(m) && isNew(m)).length;
      final diversOnly = items
          .where((m) => current.contains(m.id) && divers.contains(m.id))
          .where(isNew)
          .length;
      // Counted from a moment, only new media keep a dive in: Home's hint
      // names only dives that brought something new to offer.
      final canTag = items.any((m) => open.contains(m.id) && isNew(m));
      if (toLookAt == 0 && !canTag) continue;
      dives.add(
        PlannedDive(
          diveId: id,
          items: items.length,
          toLookAt: toLookAt,
          videos: _videosOf(items),
          diversOnly: diversOnly,
        ),
      );
    }
    // One pass over every item: what a run opens and what looking at
    // everything again would open both come from it.
    final missing = !countNotOnDevice
        ? const <String>{}
        : await notOnDeviceIds(
            all,
            libraryOriginalHere: _libraryOriginalHere,
            cachedHere: _cachedHere,
            fileExists: _fileExists,
          );
    final planned = {for (final d in dives) d.diveId};
    final notOnDevice = all
        .where(
          (m) =>
              missing.contains(m.id) &&
              hasWork(m) &&
              planned.contains(diveOf[m.id]),
        )
        .length;
    return SpeciesBatchPlan(
      dives: dives,
      notOnDevice: notOnDevice,
      recheckDives: [
        for (final id in withMedia)
          PlannedDive(
            diveId: id,
            items: looked[id]!.length,
            toLookAt: looked[id]!.length,
            videos: _videosOf(looked[id]!),
          ),
      ],
      recheckNotOnDevice: missing.length,
    );
  }
}

int _videosOf(List<MediaItem> items) =>
    items.where((m) => m.mediaType == MediaType.video).length;
