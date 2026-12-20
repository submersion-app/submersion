import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_tags_sitting.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_link_providers.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_chip.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_form_block.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_load_failed.dart';

/// A buddy's tags (issue #5814), the twin of the dive centre's: a titled
/// column of tag chips. In the page's sitting ([editing]) it is the tag
/// picker, its choice held until Save; [shown] is the sitting a closed card
/// shows. [onTagTap] opens the Buddies list filtered to the tag.
class BuddyTagsSection extends ConsumerWidget {
  const BuddyTagsSection({
    super.key,
    required this.buddyId,
    this.editing,
    this.shown,
    this.onTagTap,
  });

  final String buddyId;
  final EditSession<Buddy>? editing;
  final EditSession<Buddy>? shown;
  final void Function(BuildContext context, WidgetRef ref, Tag tag)? onTagTap;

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
    EditSession<Buddy>? sitting,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final stored =
        ref
            .watch(
              tagsForItemProvider((scope: TagScope.buddies, itemId: buddyId)),
            )
            .value ??
        const <Tag>[];
    final tags = sitting == null
        ? stored
        : buddyTagsList.current(sitting) ?? stored;
    final title = l10n.diveLog_detail_section_tags;

    if (editing case final session?) {
      if (buddyTagsList.failed(session)) {
        return SittingLoadFailed(onRetry: () => buddyTagsList.load(session));
      }
      if (buddyTagsList.current(session) == null) {
        return const Padding(
          padding: EdgeInsets.all(Spacing.s16),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      return TagFormBlock(
        label: title,
        selectedTags: tags,
        onTagsChanged: (next) => buddyTagsList.set(session, next),
        scope: TagScope.buddies,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            if (sitting != null) RecordCardPencil(cardTitle: title),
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
                tooltip: onTagTap == null
                    ? null
                    : l10n.buddies_detail_showBuddiesWith(tag.name),
                onTap: onTagTap == null
                    ? null
                    : () => onTagTap!(context, ref, tag),
              ),
          ],
        ),
      ],
    );
  }
}
