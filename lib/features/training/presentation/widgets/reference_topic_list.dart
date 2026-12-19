import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/presentation/reference_topics.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Reference tab's topics as a list: each row leads with the topic's
/// icon, names it and says what it covers. [selectedId] marks the topic the
/// desktop split shows beside the list.
class ReferenceTopicList extends StatelessWidget {
  const ReferenceTopicList({
    super.key,
    required this.onSelected,
    this.selectedId,
  });

  /// Called with the id of the topic tapped.
  final ValueChanged<String> onSelected;

  /// The topic open beside the list, if any.
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      key: const ValueKey('reference_topic_list'),
      padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
      children: [
        for (final topic in ReferenceTopic.values)
          KeyedSubtree(
            key: ValueKey('reference_topic_${topic.id}'),
            child: ListTile(
              leading: Icon(topic.icon),
              title: Text(referenceTopicTitle(l10n, topic)),
              subtitle: Text(referenceTopicSubtitle(l10n, topic)),
              trailing: const Icon(Icons.chevron_right),
              selected: topic.id == selectedId,
              onTap: () => onSelected(topic.id),
            ),
          ),
      ],
    );
  }
}
