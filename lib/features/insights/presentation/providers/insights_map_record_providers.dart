import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';

/// The data of the Insights map's record layers (issue #6086). Each follows
/// the Insights filter and the diver, ticks on the tables Insights reads,
/// stays alive five minutes after its last listener and waits for the
/// filter's caches, as the map's other providers do. A layer that is off
/// watches none of them.

/// The entry and exit fixes of the dives under the Insights filter.
final mapDiveFixesProvider = FutureProvider<MapDiveFixes>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapDiveFixes(diverId: diverId, filter: filter);
});

/// The records and extremes under the Insights filter, each placed at its
/// dive's site where the map can draw it.
///
/// The seven records are the Records page's own (the same provider, so the
/// two never disagree); the three extremes are read here.
final mapRecordEntriesProvider = FutureProvider<List<MapRecordEntry>>((
  ref,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  final records = await ref.watch(filteredDiveRecordsProvider.future);

  MapRecordEntry? entry(
    MapRecordKind kind,
    DiveRecord? record,
    double? Function(DiveRecord r) value,
  ) => record == null
      ? null
      : MapRecordEntry(
          kind: kind,
          diveId: record.diveId,
          diveNumber: record.diveNumber,
          date: record.dateTime,
          siteName: record.siteName,
          value: value(record),
        );

  final unplaced = [
    ?entry(MapRecordKind.deepest, records.deepestDive, (r) => r.maxDepth),
    ?entry(
      MapRecordKind.longest,
      records.longestDive,
      (r) => r.runtime?.inSeconds.toDouble(),
    ),
    ?entry(MapRecordKind.coldest, records.coldestDive, (r) => r.waterTemp),
    ?entry(MapRecordKind.warmest, records.warmestDive, (r) => r.waterTemp),
    ?entry(MapRecordKind.shallowest, records.shallowestDive, (r) => r.maxDepth),
    ?entry(MapRecordKind.first, records.firstDive, (_) => null),
    ?entry(MapRecordKind.last, records.lastDive, (_) => null),
  ];
  final places = await repository.getMapDivePlaces([
    for (final e in unplaced) e.diveId,
  ]);
  return [
    for (final e in unplaced)
      e.placedAt(places[e.diveId]?.siteName, places[e.diveId]?.position),
    ...await repository.getMapExtremes(diverId: diverId, filter: filter),
  ];
});

/// The sites with dives planned and not yet dived, under the view filter.
final mapPlannedSitesProvider = FutureProvider<MapPlannedSites>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  // "Next" is counted from the start of today, so the answer goes stale at
  // midnight with no table written. Read again once the day has turned: a
  // map opened on Tuesday must not still call Monday's plan the next one.
  final now = ref.watch(siteMapClockProvider)();
  final tomorrow = DateTime.utc(now.year, now.month, now.day + 1);
  final dayTurns = Timer(
    tomorrow.difference(now) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  ref.onDispose(dayTurns.cancel);
  await awaitInsightsFilterCaches(ref);
  return repository.getMapPlannedSites(
    diverId: diverId,
    filter: filter,
    now: now,
  );
});
