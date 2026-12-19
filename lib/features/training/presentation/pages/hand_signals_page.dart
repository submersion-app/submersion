import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/signal_strings.dart';
import 'package:submersion/features/training/presentation/widgets/reference_briefing_note.dart';
import 'package:submersion/features/training/presentation/widgets/signal_group_grid.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/pane_header_bar.dart';

/// The hand signals topic of Training's Reference tab (#5864): a read-only
/// reference of dive hand, surface and light signals, for refreshing them
/// before a trip.
///
/// It opens with a note that signals vary, then each group under its heading
/// as a grid of cards, and closes with the illustrations' credit. On its own
/// page (a phone) it has an app bar with a back arrow; [embedded] in the
/// desktop detail pane beside the topic list it has a pane header instead.
class HandSignalsPage extends StatelessWidget {
  const HandSignalsPage({super.key, this.embedded = false});

  /// Whether this shows in the desktop detail pane rather than as a page of
  /// its own.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final title = context.l10n.training_reference_handSignals_title;
    final list = _list(context);
    if (embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaneHeaderBar(
            title: Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          Expanded(child: list),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: list,
    );
  }

  Widget _list(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    const side = EdgeInsets.symmetric(horizontal: Spacing.s16);
    return CustomScrollView(
      key: const ValueKey('hand_signals_list'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s16,
            Spacing.s16,
            Spacing.s8,
          ),
          sliver: SliverToBoxAdapter(
            child: ReferenceBriefingNote(
              text: l10n.training_signals_briefingNote,
            ),
          ),
        ),
        for (final group in SignalGroup.values) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s16,
              Spacing.s16,
              Spacing.s8,
            ),
            sliver: SliverToBoxAdapter(
              child: Semantics(
                header: true,
                child: Text(
                  signalGroupTitle(l10n, group),
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: side,
            sliver: SliverToBoxAdapter(
              child: SignalGroupGrid(entries: signalsIn(group)),
            ),
          ),
        ],
        SliverPadding(
          padding: const EdgeInsets.all(Spacing.s16),
          sliver: SliverToBoxAdapter(
            child: Text(
              l10n.training_signals_credit,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
