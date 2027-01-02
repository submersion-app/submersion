import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_type_sections.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_picker.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_sections_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

/// The types of gear whose sections differ from the shared choice (issue
/// #4185), each opening its own choice. The usual way in is an item's menu;
/// this page is where a diver finds the differences again.
class EquipmentTypeSectionsPage extends ConsumerWidget {
  const EquipmentTypeSectionsPage({super.key});

  Future<void> _choose(BuildContext context) async {
    final choice = await showEquipmentTypePicker(
      context,
      title: context.l10n.settings_equipmentTypeSections_choose,
      selected: null,
    );
    final type = choice?.type;
    if (type == null || !context.mounted) return;
    await showEquipmentTypeSections(context, type);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final byType = ref.watch(
      settingsProvider.select((s) => s.equipmentTypeSections),
    );
    final types = byType.types.sortedByLocalizedName(l10n);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_equipmentTypeSections_title)),
      body: ListView(
        children: [
          const ViewOnlySettingsNote(),
          Padding(
            padding: const EdgeInsets.all(Spacing.s16),
            child: Text(
              l10n.settings_equipmentTypeSections_hint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final type in types)
            ViewOnlyLock(
              key: ValueKey(type),
              child: ListTile(
                title: Text(type.localizedName(l10n)),
                subtitle: Text(_summary(context, byType, type)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showEquipmentTypeSections(context, type),
              ),
            ),
          if (offersLogbookChanges)
            ListTile(
              key: const ValueKey('equipment-type-sections-choose'),
              leading: const Icon(Icons.add),
              title: Text(l10n.settings_equipmentTypeSections_choose),
              onTap: () => _choose(context),
            ),
        ],
      ),
    );
  }

  /// What [type] sets for itself: "3 hidden", "1 shown" or both.
  String _summary(
    BuildContext context,
    EquipmentTypeSections byType,
    EquipmentType type,
  ) {
    final l10n = context.l10n;
    final own = byType.sectionsOf(type).values;
    final hidden = own.where((visible) => !visible).length;
    final shown = own.length - hidden;
    return [
      if (hidden > 0) l10n.settings_equipmentTypeSections_hidden(hidden),
      if (shown > 0) l10n.settings_equipmentTypeSections_shown(shown),
    ].join(' · ');
  }
}
