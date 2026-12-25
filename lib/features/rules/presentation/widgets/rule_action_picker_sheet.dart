import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/domain/site_rule_field.dart';
import 'package:submersion/features/rules/presentation/rule_action_groups.dart';
import 'package:submersion/features/rules/presentation/rule_labels.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One kind of action the picker offers, before its values are chosen.
/// Exactly one of the field or collection members is set, or neither for
/// an append.
class RuleActionTemplate {
  const RuleActionTemplate.diveField(BulkField this.diveField)
    : siteField = null,
      diveCollection = null,
      siteCollection = null,
      mode = null,
      subject = RuleSubject.dives;

  const RuleActionTemplate.siteField(SiteRuleField this.siteField)
    : diveField = null,
      diveCollection = null,
      siteCollection = null,
      mode = null,
      subject = RuleSubject.sites;

  const RuleActionTemplate.diveMembership(
    DiveCollection this.diveCollection,
    MembershipMode this.mode,
  ) : diveField = null,
      siteField = null,
      siteCollection = null,
      subject = RuleSubject.dives;

  const RuleActionTemplate.siteMembership(
    SiteCollection this.siteCollection,
    MembershipMode this.mode,
  ) : diveField = null,
      siteField = null,
      diveCollection = null,
      subject = RuleSubject.sites;

  const RuleActionTemplate.append(this.subject)
    : diveField = null,
      siteField = null,
      diveCollection = null,
      siteCollection = null,
      mode = null;

  final RuleSubject subject;
  final BulkField? diveField;
  final SiteRuleField? siteField;
  final DiveCollection? diveCollection;
  final SiteCollection? siteCollection;
  final MembershipMode? mode;

  /// The template an existing action was made from, for editing it.
  static RuleActionTemplate? of(RuleAction a) => switch (a) {
    SetDiveFieldAction(:final field) => RuleActionTemplate.diveField(field),
    SetSiteFieldAction(:final field) => RuleActionTemplate.siteField(field),
    DiveMembershipAction(:final collection, :final mode) =>
      RuleActionTemplate.diveMembership(collection, mode),
    SiteMembershipAction(:final collection, :final mode) =>
      RuleActionTemplate.siteMembership(collection, mode),
    AppendDiveNotesAction() => const RuleActionTemplate.append(
      RuleSubject.dives,
    ),
    AppendSiteDescriptionAction() => const RuleActionTemplate.append(
      RuleSubject.sites,
    ),
    UnknownRuleAction() => null,
  };

  /// The full wording of the action ("Set dive mode"), as the action
  /// editor's title and the rule summary show it.
  String label(AppLocalizations l) {
    if (diveField != null) {
      return l.rules_picker_set(ruleDiveFieldLabel(l, diveField!));
    }
    if (siteField != null) {
      return l.rules_picker_set(ruleSiteFieldLabel(l, siteField!));
    }
    final collection = diveCollection != null
        ? ruleDiveCollectionLabel(l, diveCollection!)
        : siteCollection != null
        ? ruleSiteCollectionLabel(l, siteCollection!)
        : null;
    if (collection != null) {
      return _capitalized(
        mode == MembershipMode.add
            ? l.rules_picker_add(collection)
            : l.rules_picker_remove(collection),
      );
    }
    return subject == RuleSubject.dives
        ? l.rules_picker_appendNotes
        : l.rules_picker_appendDescription;
  }

  /// The entry under its picker heading (#5997): a field shows its name
  /// alone, without the verb; memberships and appends keep [label], since
  /// each collection offers both an add and a remove entry.
  String pickerLabel(AppLocalizations l) {
    if (diveField != null) {
      return _capitalized(ruleDiveFieldLabel(l, diveField!));
    }
    if (siteField != null) {
      return _capitalized(ruleSiteFieldLabel(l, siteField!));
    }
    return label(l);
  }

  static String _capitalized(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  String get key =>
      diveField?.name ??
      siteField?.name ??
      '${diveCollection?.name ?? siteCollection?.name ?? 'append'}'
          '_${mode?.name ?? subject.name}';
}

/// Every action a [subject] rule can take, in the picker's grouped order.
List<RuleActionTemplate> ruleActionTemplates(RuleSubject subject) => [
  for (final s in ruleActionSections(subject)) ...s.templates,
];

/// The searchable "+ Add action" list.
Future<RuleActionTemplate?> showRuleActionPicker(
  BuildContext context,
  RuleSubject subject,
) => showModalBottomSheet<RuleActionTemplate>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _PickerSheet(sections: ruleActionSections(subject)),
);

class _PickerSheet extends StatefulWidget {
  const _PickerSheet({required this.sections});

  final List<RuleActionSection> sections;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final shown = filterRuleActionSections(widget.sections, _search, l10n);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Spacing.s16,
                  Spacing.s16,
                  Spacing.s16,
                  Spacing.s8,
                ),
                child: TextField(
                  key: const ValueKey('rule_action_search'),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: l10n.rules_picker_search,
                  ),
                  onChanged: (s) => setState(() => _search = s),
                ),
              ),
              if (shown.isEmpty)
                // Scrolls, as a landscape keyboard can leave less than its
                // height.
                Flexible(
                  child: SingleChildScrollView(
                    key: const ValueKey('rule_pick_none'),
                    padding: const EdgeInsets.all(Spacing.s24),
                    child: Text(
                      l10n.rules_picker_noMatch,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView(
                    // A new search starts at the top, not at the last offset.
                    key: ValueKey(_search),
                    shrinkWrap: true,
                    children: [
                      for (final s in shown) ...[
                        _GroupHeading(s.group),
                        for (final t in s.templates)
                          ListTile(
                            key: ValueKey('rule_pick_${t.key}'),
                            title: Text(t.pickerLabel(l10n)),
                            onTap: () => Navigator.of(context).pop(t),
                          ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A group's name above its entries, announced as a heading.
class _GroupHeading extends StatelessWidget {
  const _GroupHeading(this.group);

  final RuleActionGroup group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Padding(
        key: ValueKey('rule_pick_group_${group.name}'),
        padding: const EdgeInsetsDirectional.fromSTEB(
          Spacing.s16,
          Spacing.s16,
          Spacing.s16,
          Spacing.s4,
        ),
        child: Text(
          group.localizedName(context.l10n),
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
