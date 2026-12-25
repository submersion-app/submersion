import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/open_chart_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the dive list on the dives [diveIds], which the card that asks
/// calls [row]; replaced in tests.
typedef MapGroupDivesOpener =
    void Function(
      BuildContext context,
      WidgetRef ref,
      String row,
      List<String> diveIds,
    );

/// The dive list on the dives of an Entry and exit points card: those of
/// [diveIds] still in scope, as every other card's list is.
void openEntryExitDives(
  BuildContext context,
  WidgetRef ref,
  String row,
  List<String> diveIds,
) {
  openChartDives(
    context,
    ref,
    chart: context.l10n.insights_map_layer_entryExit,
    row: row,
    load: (repository, diverId, scope) => repository.getInScopeDiveIdsAmong(
      diveIds,
      diverId: diverId,
      filter: scope,
    ),
  );
}

/// The card of a merged Entry and exit points mark that holds more dives
/// than can be spread in place (issue #6086): how many dives, the site
/// when they share one, the days they span, and a way to their list.
///
/// A diver with a GPS dive computer and a home site has every dive from
/// that shore under one mark at any zoom, hundreds of them or thousands.
class EntryExitGroupCard extends ConsumerWidget {
  const EntryExitGroupCard({
    super.key,
    required this.diveIds,
    required this.openDives,
  });

  final List<String> diveIds;
  final MapGroupDivesOpener openDives;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapDiveFixesProvider);
    final wanted = diveIds.toSet();
    final fixes = [
      for (final f in async.value?.fixes ?? const <MapDiveFix>[])
        if (wanted.contains(f.diveId)) f,
    ];
    if (fixes.isEmpty) {
      // Gone from the loaded data: close. While it loads, wait.
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);

    var first = fixes.first.date, last = first;
    for (final f in fixes) {
      if (f.date.isBefore(first)) first = f.date;
      if (f.date.isAfter(last)) last = f.date;
    }
    final sites = {for (final f in fixes) f.siteName};
    final title = l10n.insights_map_card_dives(fixes.length);
    return MapRecordCard(
      title: title,
      facts: [
        // Named only when every dive is from the one site.
        if (sites.length == 1) ?sites.single,
        units.formatDate(first) == units.formatDate(last)
            ? units.formatDate(first)
            : units.formatDateRange(first, last, l10n: l10n),
      ],
      actions: [
        TextButton(
          onPressed: () =>
              openDives(context, ref, title, [for (final f in fixes) f.diveId]),
          child: Text(l10n.insights_chart_viewDives),
        ),
      ],
    );
  }
}
