import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Picks several of the diver's buddies at once (issue #5814): a group's
/// members. Returns the chosen ids, or null when dismissed.
Future<Set<String>?> showBuddyMultiSelectSheet(
  BuildContext context, {
  required Set<String> initial,
}) => showModalBottomSheet<Set<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => DraggableScrollableSheet(
    initialChildSize: 0.8,
    minChildSize: 0.5,
    maxChildSize: 0.95,
    expand: false,
    builder: (_, scroll) =>
        _BuddyMultiSelect(initial: initial, scrollController: scroll),
  ),
);

class _BuddyMultiSelect extends ConsumerStatefulWidget {
  const _BuddyMultiSelect({
    required this.initial,
    required this.scrollController,
  });

  final Set<String> initial;
  final ScrollController scrollController;

  @override
  ConsumerState<_BuddyMultiSelect> createState() => _BuddyMultiSelectState();
}

class _BuddyMultiSelectState extends ConsumerState<_BuddyMultiSelect> {
  late Set<String> _chosen = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final folded = foldForSearch(_query.trim());
    final buddies = [
      for (final b in ref.watch(allBuddiesProvider).value ?? const [])
        if (folded.isEmpty || foldForSearch(b.labelWithSuffix).contains(folded))
          b,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s8,
            Spacing.s8,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.buddies_groups_addMembers,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(_chosen),
                child: Text(l10n.common_action_done),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l10n.buddies_groups_searchBuddies,
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: widget.scrollController,
            itemCount: buddies.length,
            itemBuilder: (context, index) {
              final buddy = buddies[index];
              return CheckboxListTile(
                value: _chosen.contains(buddy.id),
                title: Text(
                  // With its suffix, as every buddy list shows it (#5795).
                  buddy.labelWithSuffix,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onChanged: (on) => setState(
                  () => _chosen = on == true
                      ? {..._chosen, buddy.id}
                      : {
                          for (final id in _chosen)
                            if (id != buddy.id) id,
                        },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
