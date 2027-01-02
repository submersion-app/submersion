import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the diver chose; [id] is null for all buddies. A dismissed dialog
/// gives no choice at all.
typedef BuddyChoice = ({String? id});

/// Picks one of [buddies], or all of them, from a list that can be
/// searched. Built as it scrolls, where a dropdown lays out every entry
/// first: a long log names well over a thousand people.
Future<BuddyChoice?> showBuddyChoice(
  BuildContext context, {
  required List<MapBuddy> buddies,
  required String? current,
}) => showDialog<BuddyChoice>(
  context: context,
  builder: (_) => _BuddyChoiceDialog(buddies: buddies, current: current),
);

class _BuddyChoiceDialog extends StatefulWidget {
  const _BuddyChoiceDialog({required this.buddies, required this.current});

  final List<MapBuddy> buddies;
  final String? current;

  @override
  State<_BuddyChoiceDialog> createState() => _BuddyChoiceDialogState();
}

class _BuddyChoiceDialogState extends State<_BuddyChoiceDialog> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final query = foldForSearch(_search.trim());
    final rows = <(String? id, String label, int? dives)>[
      if (query.isEmpty) (null, l10n.insights_map_buddies_all, null),
      for (final b in widget.buddies)
        if (query.isEmpty || foldForSearch(b.label).contains(query))
          (b.id, b.label, b.dives),
    ];
    return AlertDialog(
      title: Text(l10n.insights_map_buddies_option),
      contentPadding: const EdgeInsets.only(top: Spacing.s16),
      content: SizedBox(
        width: 480,
        height: math.min(MediaQuery.sizeOf(context).height * 0.6, 520),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: l10n.buddies_picker_searchHint,
                ),
                onChanged: (value) => setState(() => _search = value),
              ),
            ),
            const SizedBox(height: Spacing.s8),
            Expanded(
              child: rows.isEmpty
                  ? Center(child: Text(l10n.buddies_picker_noBuddiesFound))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final (id, label, dives) = rows[index];
                        return ListTile(
                          selected: id == widget.current,
                          title: Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: dives == null ? null : Text('$dives'),
                          onTap: () => Navigator.of(context).pop((id: id)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
      ],
    );
  }
}
