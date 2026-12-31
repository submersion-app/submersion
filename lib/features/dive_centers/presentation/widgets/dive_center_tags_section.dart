import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_tags_sitting.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_query_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_link_providers.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_chip.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_form_block.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_load_failed.dart';

/// Opens the dive centre list showing only the centres tagged [tag] (issue
/// #5286), the centre twin of `openSitesWithTag`. The list's query is
/// replaced, not merged, so a leftover condition cannot hide some of the
/// tag's centres.
void openCentersWithTag(BuildContext context, WidgetRef ref, Tag tag) {
  ref.read(diveCenterQueryProvider.notifier).state = ConditionNode(
    FieldPath(const ['tags']),
    QueryOp.inList,
    ListValue([RefValue(tag.id, tag.name)]),
  );
  context.go('/dive-centers');
}

/// A dive centre's tags (issue #5286): "want to try", "avoid" or any tag the
/// diver offers on centres. A chip opens the centre list filtered to its
/// tag. Matches the page's other sections: a titled column with a 16 px
/// gutter, no card.
///
/// In the page's sitting ([editing]) it is the tag picker, its choice held
/// until Save; [shown] is the sitting a closed card shows.
class DiveCenterTagsSection extends ConsumerWidget {
  const DiveCenterTagsSection({
    super.key,
    required this.centerId,
    this.editing,
    this.shown,
  });

  final String centerId;
  final EditSession<DiveCenter>? editing;
  final EditSession<DiveCenter>? shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sitting = editing ?? shown;
    if (sitting == null) return _build(context, ref, null);
    return ListenableBuilder(
      listenable: sitting,
      builder: (context, _) => _build(context, ref, sitting),
    );
  }

  Widget _build(
    BuildContext context,
    WidgetRef ref,
    EditSession<DiveCenter>? sitting,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final stored =
        ref
            .watch(
              tagsForItemProvider((scope: TagScope.centers, itemId: centerId)),
            )
            .value ??
        const <Tag>[];
    final tags = sitting == null
        ? stored
        : diveCenterTagsList.current(sitting) ?? stored;
    final title = l10n.diveLog_detail_section_tags;

    if (editing case final session?) {
      // Not before the tags are read: a pick then would have nowhere to go.
      if (diveCenterTagsList.failed(session)) {
        return SittingLoadFailed(
          onRetry: () => diveCenterTagsList.load(session),
        );
      }
      if (diveCenterTagsList.current(session) == null) {
        return const Padding(
          padding: EdgeInsets.all(Spacing.s16),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
        child: TagFormBlock(
          label: title,
          selectedTags: tags,
          onTagsChanged: (next) => diveCenterTagsList.set(session, next),
          scope: TagScope.centers,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
              RecordCardPencil(cardTitle: title),
            ],
          ),
          const SizedBox(height: Spacing.s8),
          Wrap(
            spacing: Spacing.s8,
            runSpacing: Spacing.s8,
            children: [
              for (final tag in tags)
                TagChip(
                  tag: tag,
                  tooltip: l10n.diveCenters_detail_showCentersWith(tag.name),
                  onTap: () => openCentersWithTag(context, ref, tag),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
