import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/presentation/editing/equipment_detail_section_cards.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_picker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/sheet_messenger_scope.dart';

/// Opens the choice of sections for gear of [type] (issue #4185): a sheet on
/// a phone, a dialog on a desktop, as the type picker. Each switch is saved
/// as it is flipped.
Future<void> showEquipmentTypeSections(
  BuildContext context,
  EquipmentType type,
) => showEquipmentTypeFrame<void>(
  context,
  (asSheet) => SheetMessengerScope(
    child: _EquipmentTypeSections(type: type, asSheet: asSheet),
  ),
);

class _EquipmentTypeSections extends ConsumerWidget {
  const _EquipmentTypeSections({required this.type, required this.asSheet});

  final EquipmentType type;
  final bool asSheet;

  /// Takes this type's choice over to the types the diver ticks.
  Future<void> _applyToOthers(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final settings = ref.read(settingsProvider.notifier);
    final targets = await showEquipmentTypesPicker(
      context,
      title: l10n.equipment_typeSections_applyToOthers,
      selected: const {},
      hidden: {type},
    );
    if (targets == null || targets.isEmpty) return;
    await settings.changeEquipmentTypeSections(
      (current) => current.copied(
        source: type,
        targets: targets,
        applies: equipmentDetailSectionAppliesToType,
      ),
    );
    if (!messenger.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.equipment_typeSections_applied(targets.length)),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final shared = ref.watch(
      settingsProvider.select((s) => s.equipmentDetailSections),
    );
    final byType = ref.watch(
      settingsProvider.select((s) => s.equipmentTypeSections),
    );
    final multipleDivers = ref.watch(hasMultipleDiversProvider);
    final sections = [
      for (final section in shared)
        if (equipmentDetailSectionAppliesToType(section.id, type) &&
            (section.id != EquipmentDetailSectionId.sharingHistory ||
                multipleDivers))
          section,
    ];
    final differs = byType.sectionsOf(type).isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            Spacing.s24,
            asSheet ? 0 : Spacing.s24,
            Spacing.s24,
            Spacing.s12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.equipment_typeSections_title(type.localizedName(l10n)),
                  style: asSheet
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: Spacing.s4),
              Text(
                l10n.equipment_typeSections_hint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: sections.length,
            itemBuilder: (context, index) => _SectionSwitch(
              section: sections[index],
              own: byType.visibilityOf(type, sections[index].id),
              onChanged: (visible) => ref
                  .read(settingsProvider.notifier)
                  .changeEquipmentTypeSections(
                    (current) => current.withVisibility(
                      type,
                      sections[index].id,
                      visible: visible,
                      shared: sections[index].visible,
                    ),
                  ),
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s8,
            Spacing.s16,
            Spacing.s16,
          ),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: Spacing.s8,
            children: [
              TextButton(
                key: const ValueKey('equipment-type-sections-reset'),
                onPressed: differs
                    ? () => ref
                          .read(settingsProvider.notifier)
                          .changeEquipmentTypeSections(
                            (current) => current.without(type),
                          )
                    : null,
                child: Text(l10n.equipment_typeSections_reset),
              ),
              TextButton(
                key: const ValueKey('equipment-type-sections-apply'),
                onPressed: differs ? () => _applyToOthers(context, ref) : null,
                child: Text(l10n.equipment_typeSections_applyToOthers),
              ),
              FilledButton(
                key: const ValueKey('equipment-type-sections-done'),
                // The sheet's route, above this scope's own messenger.
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.common_action_done),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One section: what it is, whether the type shows it, and whether that is
/// the type's own choice.
class _SectionSwitch extends StatelessWidget {
  const _SectionSwitch({
    required this.section,
    required this.own,
    required this.onChanged,
  });

  /// The section as the shared choice has it.
  final EquipmentDetailSectionConfig section;

  /// The type's own choice, or null where it follows the shared one.
  final bool? own;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return SwitchListTile(
      key: ValueKey('equipment-type-section-${section.id.name}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: Spacing.s24),
      title: Text(section.id.localizedDisplayName(l10n)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section.id.localizedDescription(l10n),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (own != null)
            Text(
              l10n.equipment_typeSections_differs,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
        ],
      ),
      value: own ?? section.visible,
      onChanged: onChanged,
    );
  }
}
