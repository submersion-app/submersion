import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/connections/domain/entities/connection_graph.dart';
import 'package:submersion/features/connections/domain/views/connections_display.dart';
import 'package:submersion/features/connections/domain/views/connections_view_state.dart';
import 'package:submersion/features/connections/presentation/panel/display_section.dart';
import 'package:submersion/features/connections/presentation/panel/highlight_mode_control.dart';
import 'package:submersion/features/connections/presentation/panel/summary_block.dart';
import 'package:submersion/features/connections/presentation/panel/what_to_show_section.dart';
import 'package:submersion/features/connections/presentation/providers/connections_display_provider.dart';
import 'package:submersion/features/connections/presentation/providers/connections_view_provider.dart';

class ViewTab extends ConsumerWidget {
  const ViewTab({super.key, required this.graph, this.groupCount = 0});

  final ConnectionGraph graph;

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
        WhatToShowSection(graph: graph),
        const SizedBox(height: 16),
        HighlightModeControl(groupCount: groupCount),
        if (graphView) ...[const SizedBox(height: 16), const DisplaySection()],
        if (!view.isAroundWithoutFocus && !graph.isEmpty) ...[
          const Divider(height: 24),
          SummaryBlock(graph: graph, focus: around ? view.focus : null),
        ],
      ],
    );
  }
}
