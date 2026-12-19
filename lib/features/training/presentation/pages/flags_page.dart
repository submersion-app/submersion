import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/domain/flag_catalogue.dart';
import 'package:submersion/features/training/presentation/flag_pictures.dart';
import 'package:submersion/features/training/presentation/flag_strings.dart';
import 'package:submersion/features/training/presentation/widgets/equal_height_grid.dart';
import 'package:submersion/features/training/presentation/widgets/reference_briefing_note.dart';
import 'package:submersion/features/training/presentation/widgets/reference_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/pane_header_bar.dart';

/// The flags and shapes topic of Training's Reference tab: the dive, boat,
/// code and beach flags and the dive boat signals a diver may need to
/// recognise.
///
/// It opens with a note to follow local rules on the day, then each group
/// under its heading as a grid of cards, and closes with the sources and
/// the artwork credit. On its own page (a phone) it has an app bar with a
/// back arrow; [embedded] in the desktop detail pane beside the topic list
/// it has a pane header instead.
class FlagsPage extends StatelessWidget {
  const FlagsPage({super.key, this.embedded = false});

  /// Whether this shows in the desktop detail pane rather than as a page of
  /// its own.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final title = context.l10n.training_reference_flags_title;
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
    const heading = EdgeInsets.fromLTRB(
      Spacing.s16,
      Spacing.s16,
      Spacing.s16,
      Spacing.s8,
    );
    return CustomScrollView(
      key: const ValueKey('flags_list'),
      slivers: [
        SliverPadding(
          padding: heading,
          sliver: SliverToBoxAdapter(
            child: ReferenceBriefingNote(
              text: l10n.training_flags_briefingNote,
            ),
          ),
        ),
        for (final group in FlagGroup.values) ...[
          SliverPadding(
            padding: heading,
            sliver: SliverToBoxAdapter(
              child: Semantics(
                header: true,
                child: Text(
                  flagGroupTitle(l10n, group),
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            sliver: SliverToBoxAdapter(
              child: EqualHeightGrid(
                children: [
                  for (final e in flagsIn(group)) _card(context, e, group),
                ],
              ),
            ),
          ),
        ],
        SliverPadding(
          padding: const EdgeInsets.all(Spacing.s16),
          sliver: SliverToBoxAdapter(
            child: Text(
              l10n.training_flags_sources,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, FlagEntry entry, FlagGroup group) {
    final text = flagText(context.l10n, entry);
    final where = text.where;
    return ReferenceCard(
      key: ValueKey('flag_card_${entry.id}'),
      picture: flagPicture(entry),
      frameAspectRatio: flagFrameAspectRatio(group),
      title: text.name,
      lines: [text.means, ?where],
    );
  }
}
