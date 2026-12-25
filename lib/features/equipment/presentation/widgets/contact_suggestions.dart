import 'package:flutter/material.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// At most this many buddies and dive centres are suggested at once.
const _maxSuggestions = 8;

/// What a [ContactSuggestion] names: a record of the diver's, or the text
/// just as it was typed.
enum ContactKind { buddy, center, typed }

/// One line under a field that takes a person or a shop: the Seller (issue
/// #5140) and where gear not owned came from (issue #3326).
class ContactSuggestion {
  final ContactKind kind;
  final String? id;
  final String name;

  /// What the list shows: a buddy with its name suffix (issue #5795). The
  /// pick stores [name].
  final String? shown;

  const ContactSuggestion(this.kind, this.name, [this.id, this.shown]);

  String get label => shown ?? name;
}

/// The [buddies], then the [centers], whose name holds [typed], capped.
/// None for blank text.
List<ContactSuggestion> suggestContacts(
  String typed, {
  required List<Buddy> buddies,
  required List<DiveCenter> centers,
}) {
  final query = typed.trim().toLowerCase();
  if (query.isEmpty) return const [];
  bool matches(String name) => name.toLowerCase().contains(query);
  return [
    for (final b in buddies)
      if (matches(b.labelWithSuffix))
        ContactSuggestion(ContactKind.buddy, b.name, b.id, b.labelWithSuffix),
    for (final c in centers)
      if (matches(c.name)) ContactSuggestion(ContactKind.center, c.name, c.id),
  ].take(_maxSuggestions).toList();
}

IconData contactIconFor(ContactKind kind) => switch (kind) {
  ContactKind.buddy => Icons.person_outline,
  ContactKind.center => Icons.storefront_outlined,
  ContactKind.typed => Icons.edit_outlined,
};

/// The suggestions drawn under the field, each saying what it is.
class ContactSuggestionList extends StatelessWidget {
  final double width;
  final List<ContactSuggestion> options;
  final ValueChanged<ContactSuggestion> onSelected;

  const ContactSuggestionList({
    super.key,
    required this.width,
    required this.options,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Align(
      alignment: AlignmentDirectional.topStart,
      // Only as tall as the list, so one opening upward sits on its field.
      heightFactor: 1,
      child: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width, maxHeight: 320),
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final option in options)
                ListTile(
                  dense: true,
                  leading: Icon(contactIconFor(option.kind)),
                  title: Text(
                    option.kind == ContactKind.typed
                        ? l10n.equipment_seller_keepTyped(option.name)
                        : option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: switch (option.kind) {
                    ContactKind.buddy => Text(
                      l10n.equipment_seller_kindBuddy,
                      style: theme.textTheme.labelSmall,
                    ),
                    ContactKind.center => Text(
                      l10n.equipment_seller_kindDiveCenter,
                      style: theme.textTheme.labelSmall,
                    ),
                    ContactKind.typed => null,
                  },
                  onTap: () => onSelected(option),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
