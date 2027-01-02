import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_detail_section_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

/// Settings for which cards a gear item's page shows, and in what order
/// (issue #4975).
///
/// Lists every card, also those only some types of gear have: one order
/// serves every type, and a card a type lacks is skipped where it sits. A
/// type can show or hide cards differently (issue #4185); the row above the
/// list leads to those.
class EquipmentDetailSectionsPage extends ConsumerWidget {
  const EquipmentDetailSectionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(
      settingsProvider.select((s) => s.equipmentDetailSections),
    );
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.settings_equipmentDetailSections_title),
        actions: [
          if (offersLogbookChanges)
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'reset') {
                  ref
                      .read(settingsProvider.notifier)
                      .resetEquipmentDetailSections();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'reset',
                  child: Text(
                    context.l10n.settings_diveDetailSections_resetToDefault,
                  ),
                ),
              ],
            ),
        ],
      ),
      // The head scrolls with the list: a phone on its side has no room for
      // both.
      body: ReorderableListView.builder(
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ViewOnlySettingsNote(),
            const _TypeExceptionsTile(),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                Spacing.s16,
                Spacing.s16,
                Spacing.s8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context
                        .l10n
                        .settings_diveDetailSections_configurableSections,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: Spacing.s4),
                  // A wide gear page has two columns (issue #6209): one list
                  // here orders both.
                  Text(
                    context.l10n.settings_equipmentDetailSections_wideHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
          ],
        ),
        onReorderStart: AppHaptics.of(context).reorderLifted,
        onReorderEnd: AppHaptics.of(context).reorderDropped,

        buildDefaultDragHandles: false,
        itemCount: sections.length,
        onReorderItem: (oldIndex, newIndex) => ref
            .read(settingsProvider.notifier)
            .setEquipmentDetailSections(
              EquipmentDetailSectionConfig.moveRenderedSection(
                sections,
                [for (final s in sections) s.id],
                oldIndex,
                newIndex,
              ),
            ),
        itemBuilder: (context, index) {
          final section = sections[index];
          return ViewOnlyLock(
            key: ValueKey(section.id),
            child: _SectionTile(
              section: section,
              index: index,
              onToggle: (visible) => ref
                  .read(settingsProvider.notifier)
                  .setEquipmentDetailSections([
                    for (final s in sections)
                      if (s.id == section.id)
                        s.copyWith(visible: visible)
                      else
                        s,
                  ]),
            ),
          );
        },
      ),
    );
  }
}

/// Names the types whose cards differ from this list, and opens them.
class _TypeExceptionsTile extends ConsumerWidget {
  const _TypeExceptionsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final types = ref
        .watch(equipmentTypeSectionDifferencesProvider)
        .keys
        .sortedByLocalizedName(l10n);
    return ListTile(
      key: const ValueKey('equipment-type-sections-entry'),
      leading: const Icon(Icons.tune),
      title: Text(l10n.settings_equipmentTypeSections_title),
      subtitle: Text(
        types.isEmpty
            ? l10n.settings_equipmentTypeSections_none
            : types.map((type) => type.localizedName(l10n)).join(', '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/settings/equipment-detail-sections/types'),
    );
  }
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({
    required this.section,
    required this.index,
    required this.onToggle,
  });

  final EquipmentDetailSectionConfig section;
  final int index;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: section.visible ? 1.0 : 0.5,
      child: ListTile(
        leading: ReorderableDragStartListener(
          index: index,
          child: const Icon(Icons.drag_handle),
        ),
        title: Text(
          section.id.localizedDisplayName(context.l10n),
          style: theme.textTheme.bodyLarge,
        ),
        subtitle: Text(
          [
            section.id.localizedDescription(context.l10n),
            if (section.id == EquipmentDetailSectionId.condition)
              context.l10n.equipment_typeSections_conditionHint,
          ].join('\n'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: Switch(value: section.visible, onChanged: onToggle),
      ),
    );
  }
}
