import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/connections/domain/entities/connection_graph.dart';
import 'package:submersion/features/connections/domain/views/connections_view_state.dart';
import 'package:submersion/features/connections/presentation/panel/around_controls.dart';
import 'package:submersion/features/connections/presentation/panel/map_editor.dart';
import 'package:submersion/features/connections/presentation/panel/mode_switch.dart';
import 'package:submersion/features/connections/presentation/panel/preset_grid.dart';
import 'package:submersion/features/connections/presentation/providers/connections_view_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The top of the View tab: which map is on screen and what to pick
/// instead. The mode switch, a line saying what the mode is for, then the
/// map cards and editor (Everything) or the search and reach (Around one).
class WhatToShowSection extends ConsumerWidget {
  const WhatToShowSection({
    super.key,
    required this.graph,
    this.firstMapsKeys = const [],
  });

  final ConnectionGraph graph;

  /// Passed to the first row of map cards; see `PresetGrid.firstRowKeys`.
  final List<GlobalKey> firstMapsKeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final around = ref.watch(
      connectionsViewProvider.select((v) => v.mode == ConnectionsMode.around),
    );
    return Column(
      key: const ValueKey('what-to-show'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.connections_whatToShow_title,
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: Spacing.s8),
        const ModeSwitch(),
        const SizedBox(height: Spacing.s6),
        Text(
          around
              ? l10n.connections_mode_aroundHint
              : l10n.connections_mode_mapHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Spacing.s8),
        if (around)
          AroundControls(graph: graph)
        else ...[
          PresetGrid(firstRowKeys: firstMapsKeys),
          const SizedBox(height: Spacing.s8),
          const MapEditor(),
        ],
      ],
    );
  }
}
