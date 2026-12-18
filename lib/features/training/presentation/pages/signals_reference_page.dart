import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/signal_strings.dart';
import 'package:submersion/features/training/presentation/widgets/signal_group_grid.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/pane_header_bar.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';
import 'package:submersion/shared/widgets/section_title_toggle.dart';

/// Training's Signals tab (#5864): a read-only reference of dive hand,
/// surface and light signals, for refreshing them before a trip.
///
/// It opens with a note that signals vary, then each group under its heading
/// as a grid of cards, and closes with the illustrations' credit. There is
/// nothing to add or select, so the header shows the tab switch alone: in
/// the app bar on a phone, in a pane bar on a wide window, as the other
/// tabs' headers are.
class SignalsReferencePage extends StatelessWidget {
  const SignalsReferencePage({super.key, required this.headerTitle});

  final SectionHeaderTitle headerTitle;

  @override
  Widget build(BuildContext context) {
    final list = _list(context);
    if (ResponsiveBreakpoints.isMasterDetail(context)) {
      return Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaneHeaderBar(
              title: headerTitle.build(context, SectionHeaderSlot.pane, null),
              titleWidth: headerTitle.paneTitleWidth?.call(context),
            ),
            Expanded(child: list),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: headerTitle.pinAppBar(
        AppBar(
          titleSpacing: SectionTitleToggle.appBarTitleSpacing,
          title: headerTitle.build(context, SectionHeaderSlot.appBar, null),
          toolbarHeight: headerTitle.appBarHeight(context, null),
        ),
      ),
      body: list,
    );
  }

  Widget _list(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    const side = EdgeInsets.symmetric(horizontal: Spacing.s16);
    return CustomScrollView(
      key: const ValueKey('signals_reference_list'),
      slivers: [
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s16,
            Spacing.s16,
            Spacing.s8,
          ),
          sliver: SliverToBoxAdapter(child: _BriefingNote()),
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

/// The note that opens the list: signals differ, so agree them first.
class _BriefingNote extends StatelessWidget {
  const _BriefingNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Spacing.s12,
          children: [
            Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
            Expanded(
              child: Text(
                context.l10n.training_signals_briefingNote,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
