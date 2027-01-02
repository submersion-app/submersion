import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_detail_section_providers.dart';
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
  (asSheet) => SafeArea(
    top: false,
    child: _EquipmentTypeSections(type: type, asSheet: asSheet),
  ),
);

/// Below this height, at the normal text size, the title and the buttons
/// scroll with the switches: a phone on its side has no room for both.
const _roomyHeight = 360.0;

class _EquipmentTypeSections extends ConsumerStatefulWidget {
  const _EquipmentTypeSections({required this.type, required this.asSheet});

  final EquipmentType type;
  final bool asSheet;

  @override
  ConsumerState<_EquipmentTypeSections> createState() =>
      _EquipmentTypeSectionsState();
}

class _EquipmentTypeSectionsState
    extends ConsumerState<_EquipmentTypeSections> {
  /// Under the sheet's own messenger, which covers the switches alone: a
  /// message never lies over the buttons.
  final _listKey = GlobalKey();

  EquipmentType get _type => widget.type;

  /// Takes this type's choice over to the types the diver ticks, among
  /// [targets]. Their own choice for other sections stays.
  Future<void> _applyToOthers(
    Map<EquipmentDetailSectionId, bool> differences,
    Set<EquipmentType> targets,
    bool Function(EquipmentDetailSectionId id, EquipmentType type) offered,
  ) async {
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider.notifier);
    final picked = await showEquipmentTypesPicker(
      context,
      title: l10n.equipment_typeSections_applyToOthers,
      selected: const {},
      hidden: EquipmentType.values.toSet().difference(targets),
    );
    if (picked == null || picked.isEmpty) return;
    await settings.changeEquipmentTypeSections(
      (current) => current.copied(
        sections: differences,
        targets: picked,
        offered: offered,
      ),
    );
    final list = _listKey.currentContext;
    if (list == null || !list.mounted) return;
    ScaffoldMessenger.of(list).showSnackBar(
      SnackBar(
        content: Text(l10n.equipment_typeSections_applied(picked.length)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shared = ref.watch(
      settingsProvider.select((s) => s.equipmentDetailSections),
    );
    final byType = ref.watch(
      settingsProvider.select((s) => s.equipmentTypeSections),
    );
    final multipleDivers = ref.watch(hasMultipleDiversProvider);
    bool offered(EquipmentDetailSectionId id, EquipmentType type) =>
        equipmentTypeOffersSection(id, type, multipleDivers: multipleDivers);

    final sections = [
      for (final section in shared)
        if (offered(section.id, _type)) section,
    ];
    final differences = byType.differencesOf(_type, shared, offered: offered);
    final targets = {
      for (final target in EquipmentType.values)
        if (target != _type &&
            differences.keys.any((id) => offered(id, target)))
          target,
    };
    final header = _header(context);
    final buttons = _buttons(
      context,
      // Also for an entry the shared choice matches now: it would part from
      // the shared choice again at the next change there.
      onReset: byType.sectionsOf(_type).isNotEmpty
          ? () => ref
                .read(settingsProvider.notifier)
                .changeEquipmentTypeSections(
                  (current) => current.without(_type),
                )
          : null,
      onApply: targets.isEmpty
          ? null
          : () => _applyToOthers(differences, targets, offered),
    );
    final switches = [
      for (final section in sections)
        _SectionSwitch(
          section: section,
          visible: byType.visibilityOf(_type, section.id) ?? section.visible,
          onChanged: (visible) => ref
              .read(settingsProvider.notifier)
              .changeEquipmentTypeSections(
                (current) => current.withVisibility(
                  _type,
                  section.id,
                  visible: visible,
                  shared: section.visible,
                ),
              ),
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Measured at a text size: a scaler may enlarge a length this big
        // by less.
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final roomy = constraints.maxHeight >= _roomyHeight * textScale;
        final list = SheetMessengerScope(
          child: ListView(
            key: _listKey,
            children: [if (!roomy) header, ...switches, if (!roomy) buttons],
          ),
        );
        if (!roomy) return list;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const Divider(height: 1),
            Expanded(child: list),
            const Divider(height: 1),
            buttons,
          ],
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        Spacing.s24,
        widget.asSheet ? 0 : Spacing.s24,
        Spacing.s24,
        Spacing.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.equipment_typeSections_title(_type.localizedName(l10n)),
              style: widget.asSheet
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
    );
  }

  Widget _buttons(
    BuildContext context, {
    required VoidCallback? onReset,
    required VoidCallback? onApply,
  }) {
    final l10n = context.l10n;
    return Padding(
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
            onPressed: onReset,
            child: Text(l10n.equipment_typeSections_reset),
          ),
          TextButton(
            key: const ValueKey('equipment-type-sections-apply'),
            onPressed: onApply,
            child: Text(l10n.equipment_typeSections_applyToOthers),
          ),
          FilledButton(
            key: const ValueKey('equipment-type-sections-done'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.common_action_done),
          ),
        ],
      ),
    );
  }
}

/// One section: what it is, whether the type shows it, and whether that is
/// the type's own choice.
class _SectionSwitch extends StatelessWidget {
  const _SectionSwitch({
    required this.section,
    required this.visible,
    required this.onChanged,
  });

  /// The section as the shared choice has it.
  final EquipmentDetailSectionConfig section;

  /// Whether the type shows it.
  final bool visible;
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
          if (section.id == EquipmentDetailSectionId.condition)
            Text(
              l10n.equipment_typeSections_conditionHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (visible != section.visible)
            Text(
              l10n.equipment_typeSections_differs,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
        ],
      ),
      value: visible,
      onChanged: onChanged,
    );
  }
}
