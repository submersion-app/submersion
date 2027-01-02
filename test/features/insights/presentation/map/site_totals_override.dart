import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

import '../../../../helpers/mock_providers.dart' show Override;

/// The map's sites as [read] gives them, whoever the diver is. [track] is
/// the read over the whole time track, which a narrowed map measures
/// against; by default it gives the same sites.
Override siteTotalsOverride(
  FutureOr<List<SiteMapAggregate>> Function(Ref ref) read, {
  FutureOr<List<SiteMapAggregate>> Function(Ref ref)? track,
}) => siteMapAggregatesReadProvider.overrideWith(
  (ref, key) =>
      key.scope == MapReadScope.ruler && track != null ? track(ref) : read(ref),
);

/// The dives the map cannot draw, as [read] gives them.
Override offMapDivesOverride(FutureOr<List<String>> Function(Ref ref) read) =>
    offMapDiveIdsReadProvider.overrideWith((ref, diverId) => read(ref));
