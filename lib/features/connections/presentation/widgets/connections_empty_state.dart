import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/connections/domain/entities/connection_kind.dart';
import 'package:submersion/features/connections/domain/views/connections_view_state.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Names the data that feeds the view, so an empty canvas is never a
/// mystery. Around mode with no centre yet asks for one instead.
/// Below this height the empty message leaves out its icon: the icon and
/// margins alone take about 150 px, more than a short phone has above the
/// sheet.
const double _shortCanvas = 240;

class ConnectionsEmptyState extends StatelessWidget {
  const ConnectionsEmptyState({
    super.key,
    required this.view,
    required this.hasAnyDives,
    this.allDivesExcluded = false,
    this.hasActiveFilter = false,
    this.buddiesWithoutSites = false,
  });

  final ConnectionsViewState view;
  final bool hasAnyDives;

  /// True when dives exist but the diver excluded every one, so they are out
  /// of the graph's scope; the message then says so rather than "no dives".
  final bool allDivesExcluded;

  /// True when the diver's own filter is what emptied the graph; the message
  /// then blames the filter rather than missing data.
  final bool hasActiveFilter;

  /// True when Who dives where found buddies on dives but no dive with both
  /// a buddy and a site; the message then asks for sites, not buddies.
  final bool buddiesWithoutSites;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final kinds = view.mode == ConnectionsMode.map
        ? view.mapSpec.kinds
        : view.aroundKinds;
    final involvesBuddies = kinds.contains(ConnectionKind.buddy);
    final text = view.isAroundWithoutFocus
        ? l10n.connections_around_prompt
        : allDivesExcluded
        ? l10n.insights_empty_allExcluded_title
        : !hasAnyDives
        ? l10n.connections_empty_noDives
        : hasActiveFilter
        ? l10n.connections_empty_filtered
        : buddiesWithoutSites
        ? l10n.connections_empty_whereNoSites
        : involvesBuddies
        ? l10n.connections_empty_buddies
        : l10n.connections_empty_sites;
    // Above a raised phone sheet the canvas can be short; the message then
    // drops the icon and the wide margin so it stays readable.
    return LayoutBuilder(
      builder: (context, constraints) {
        final short = constraints.maxHeight < _shortCanvas;
        return Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(short ? Spacing.s12 : Spacing.s32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!short) ...[
                  Icon(
                    Icons.hub_outlined,
                    size: 56,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: Spacing.s16),
                ],
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
