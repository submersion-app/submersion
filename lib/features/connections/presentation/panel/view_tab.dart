import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/connections/domain/entities/connection_graph.dart';
import 'package:submersion/features/connections/domain/views/connections_display.dart';
import 'package:submersion/features/connections/domain/views/connections_view_state.dart';
import 'package:submersion/features/connections/presentation/panel/appearance_section.dart';
import 'package:submersion/features/connections/presentation/panel/summary_block.dart';
import 'package:submersion/features/connections/presentation/panel/what_to_show_section.dart';
import 'package:submersion/features/connections/presentation/providers/connections_display_provider.dart';
import 'package:submersion/features/connections/presentation/providers/connections_view_provider.dart';

class ViewTab extends ConsumerWidget {
  const ViewTab({
    super.key,
    required this.graph,
    this.groupCount = 0,
    this.firstMapsKeys = const [],
  });

  final ConnectionGraph graph;

  /// Passed to the first row of map cards, so the page can open the phone
  /// sheet far enough to show that row.
  final List<GlobalKey> firstMapsKeys;

  /// Groups label propagation found in [graph], for the highlight key.
  final int groupCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(connectionsViewProvider);
    final around = view.mode == ConnectionsMode.around;
    final graphView = ref.watch(
      connectionsDisplayProvider.select(
        (d) => d.view == ConnectionsViewKind.graph,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WhatToShowSection(graph: graph, firstMapsKeys: firstMapsKeys),
        // No table view reads the colours, so Appearance is Graph only.
        if (graphView) ...[
          const Divider(height: Spacing.s24),
          AppearanceSection(groupCount: groupCount),
        ],
        if (!view.isAroundWithoutFocus && !graph.isEmpty) ...[
          const Divider(height: Spacing.s24),
          SummaryBlock(graph: graph, focus: around ? view.focus : null),
        ],
      ],
    );
  }
}
