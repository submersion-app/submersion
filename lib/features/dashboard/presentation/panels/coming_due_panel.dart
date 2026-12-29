import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_whole_rows.dart';
import 'package:submersion/features/documents/presentation/document_l10n.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';
import 'package:submersion/features/equipment/presentation/utils/gear_alert_marks.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_marks_line.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where a coming-due item opens.
String comingDueRoute(ComingDueItem item) => switch (item.kind) {
  ComingDueKind.gear => '/equipment/${item.id}',
  ComingDueKind.insurance => '/documents?type=insurance',
  ComingDueKind.certification => '/certifications/${item.id}',
  ComingDueKind.document => '/documents/${item.id}',
};

/// What a row calls its item: a document with no title goes by its type,
/// as the documents list names it. A gear row with no marks names the
/// service due after the item (issue #5622); one with marks puts the
/// service on their line, [comingDueDetail].
String comingDueName(AppLocalizations l10n, ComingDueItem item) {
  final type = item.documentType;
  if (item.name.trim().isEmpty && type != null) {
    return documentTypeLabel(l10n, type);
  }
  final kind = item.serviceKind;
  return kind != null && item.marks.isEmpty
      ? withServiceKind(item.name, kind)
      : item.name;
}

/// A gear row's second line: what tells it apart from same-named gear,
/// then the service due. Null when the row has no marks.
String? comingDueDetail(
  AppLocalizations l10n,
  UnitFormatter units,
  ComingDueItem item,
) => item.marks.isEmpty
    ? null
    : withServiceKind(
        gearMarksText(l10n, units, item.marks),
        item.serviceKind ?? '',
      );

/// A row read as one line, for a screen reader.
String comingDueSemantics(
  AppLocalizations l10n,
  UnitFormatter units,
  ComingDueItem item,
) => [
  comingDueName(l10n, item),
  ?comingDueDetail(l10n, units, item),
].join(gearNameSeparator);

/// Whether [item] has lapsed by [today] (a local midnight): its due day is
/// over. An item due today is still valid today, as the status lights and
/// the document reminders count it, so it is not drawn as lapsed.
bool comingDueLapsed(ComingDueItem item, DateTime today) =>
    DateTime(item.due.year, item.due.month, item.due.day).isBefore(today);

IconData _icon(ComingDueKind kind) => switch (kind) {
  ComingDueKind.gear => Icons.build_outlined,
  ComingDueKind.insurance => Icons.health_and_safety_outlined,
  ComingDueKind.certification => Icons.card_membership_outlined,
  ComingDueKind.document => Icons.folder_copy_outlined,
};

/// The next things with a date: gear services, the insurance policy,
/// certifications and documents, soonest first. Each row opens its item.
class ComingDuePanel extends ConsumerWidget {
  const ComingDuePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final items = ref.watch(homeComingDueProvider);
    final first = items.value?.firstOrNull;
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    return HomePanel(
      icon: Icons.event_outlined,
      accentKey: HomeAccentKeys.equipment,
      title: l10n.dashboard_panel_comingDue,
      // Nothing is said until the items have loaded: "nothing due" read out
      // while loading, or after a failed read, would be untrue.
      semanticsValue: !items.hasValue
          ? ''
          : first == null
          ? l10n.dashboard_panel_nothingDue
          : '${comingDueSemantics(l10n, units, first)} '
                '${units.formatDate(first.due)}',
      onTap: first == null ? null : () => context.push(comingDueRoute(first)),
      fit: HomePanelFit.clip,
      child: HomePanelAsync<List<ComingDueItem>>(
        value: items,
        isEmpty: (i) => i.isEmpty,
        emptyText: l10n.dashboard_panel_nothingDue,
        emptyIcon: Icons.event_outlined,
        // Whole rows only, as in the gear service panel (#5622); the slack
        // is each row's bottom padding.
        builder: (list) => HomeWholeRows(
          slack: 3,
          children: [
            for (final item in list)
              InkWell(
                onTap: () => context.push(comingDueRoute(item)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Icon(
                        _icon(item.kind),
                        size: 14,
                        color: comingDueLapsed(item, today)
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              comingDueName(l10n, item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                            // The marks are never cut; the service type
                            // gives way first (#5622).
                            if (item.marks.isNotEmpty)
                              GearMarksLine(
                                marks: gearMarksText(l10n, units, item.marks),
                                serviceKind: item.serviceKind,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        units.formatDate(item.due),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
