import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/presentation/reference_topics.dart';
import 'package:submersion/features/training/presentation/widgets/reference_topic_list.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/pane_header_bar.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';
import 'package:submersion/shared/widgets/section_title_toggle.dart';

/// Training's Reference tab (#5864): the reference topics, such as the hand
/// signals, as a list.
///
/// On a phone a topic opens as a page of its own at its address under this
/// tab's. On a wide window the list and the open topic sit side by side, the
/// way Certifications and Courses show a record, and the first topic opens
/// with the tab. There is nothing to add, so the header shows the tab switch
/// alone.
class ReferencePage extends StatelessWidget {
  const ReferencePage({super.key, required this.headerTitle});

  final SectionHeaderTitle headerTitle;

  /// The split's section, which names its selection and closed-pane memory.
  static const String sectionId = 'reference';

  @override
  Widget build(BuildContext context) {
    if (ResponsiveBreakpoints.isMasterDetail(context)) {
      return MasterDetailScaffold(
        sectionId: sectionId,
        rememberedSelectedId: AsyncData(ReferenceTopic.values.first.id),
        mobileDetailRoute: (id) => ReferenceTopic.byId(id)!.path,
        masterBuilder: (context, onItemSelected, selectedId) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaneHeaderBar(
              title: headerTitle.build(context, SectionHeaderSlot.pane, null),
              titleWidth: headerTitle.paneTitleWidth?.call(context),
            ),
            Expanded(
              child: ReferenceTopicList(
                selectedId: selectedId,
                onSelected: onItemSelected,
              ),
            ),
          ],
        ),
        detailBuilder: (context, id) {
          final topic = ReferenceTopic.byId(id);
          return topic == null
              ? const _PickTopic()
              : referenceTopicPage(topic, embedded: true);
        },
        summaryBuilder: (context) => const _PickTopic(),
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
      // Pushed, as Certifications and Courses open a record: a tab that was
      // itself pushed (from Home) keeps the page under it for Back.
      body: ReferenceTopicList(
        onSelected: (id) => context.push(ReferenceTopic.byId(id)!.path),
      ),
    );
  }
}

/// The desktop pane with no topic open.
class _PickTopic extends StatelessWidget {
  const _PickTopic();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Text(
          context.l10n.training_reference_pickTopic,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
