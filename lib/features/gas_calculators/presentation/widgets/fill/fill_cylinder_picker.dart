import 'package:flutter/material.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_preset_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_cylinder_picker.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('pickFillCylinder');

/// The sheet's Scan tag choice, told apart from a cylinder.
const _scan = #scan;

/// Picks a cylinder for a fill: one of the diver's own, one whose tag they
/// scan, or a preset. Resolves null when nothing was picked, after saying so
/// if that was not the diver's choice.
Future<FillCylinder?> pickFillCylinder(
  BuildContext context,
  WidgetRef ref,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = context.l10n;
  try {
    final (equipment, presets) = await (
      ref.read(activeEquipmentProvider.future),
      ref.read(tankPresetsProvider.future),
    ).wait;
    if (!context.mounted) return null;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _FillCylinderSheet(
        tanks: [
          for (final item in equipment)
            if (item.type == EquipmentType.tank) item,
        ],
        presets: presets,
      ),
    );
    if (!context.mounted) return null;
    if (choice is TankPresetEntity) {
      return FillCylinder(
        name: builtInTankPresetName(l10n, choice.name) ?? choice.displayName,
        volumeLiters: choice.volumeLiters,
        workingPressureBar: choice.workingPressureBar,
      );
    }
    final tank = switch (choice) {
      final EquipmentItem item => item,
      _scan => await scanBlenderCylinder(context, ref),
      _ => null,
    };
    if (tank == null || !context.mounted) return null;
    // A scan may have just added the tag's fill; see BlenderCylinderCard.
    ref.invalidate(fillsForEquipmentProvider(tank.id));
    final newest = await ref.read(newestFillProvider(tank.id).future);
    return FillCylinder(
      name: tank.name,
      equipmentId: tank.id,
      volumeLiters: tank.volumeL,
      workingPressureBar: tank.workingPressureBar,
      mix: newest?.gasMix,
    );
  } catch (e, stackTrace) {
    _log.error(
      'Failed to choose a cylinder for a fill',
      error: e,
      stackTrace: stackTrace,
    );
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.gasCalculators_blender_cylinderFailed)),
    );
    return null;
  }
}

class _FillCylinderSheet extends StatelessWidget {
  const _FillCylinderSheet({required this.tanks, required this.presets});

  final List<EquipmentItem> tanks;
  final List<TankPresetEntity> presets;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    Widget heading(String text) =>
        ListTile(dense: true, title: Text(text, style: textTheme.titleSmall));

    return ListView(
      shrinkWrap: true,
      children: [
        ListTile(
          title: Text(
            l10n.gasCalculators_blender_chooseCylinder,
            style: textTheme.titleMedium,
          ),
        ),
        ListTile(
          key: const Key('fill-scan-tag'),
          leading: const Icon(Icons.qr_code_scanner),
          title: Text(l10n.gasCalculators_blender_scanTag),
          onTap: () => Navigator.pop(context, _scan),
        ),
        if (tanks.isNotEmpty) ...[
          heading(l10n.diveLog_tank_ownCylinderTitle),
          for (final tank in tanks)
            ListTile(
              leading: const Icon(Icons.propane_tank_outlined),
              title: Text(tank.name),
              onTap: () => Navigator.pop(context, tank),
            ),
        ],
        if (presets.isNotEmpty) ...[
          heading(l10n.diveLog_tank_label_tankPreset),
          for (final preset in presets)
            ListTile(
              leading: Icon(
                preset.isBuiltIn ? Icons.propane_tank_outlined : Icons.star,
              ),
              title: Text(
                builtInTankPresetName(l10n, preset.name) ?? preset.displayName,
              ),
              onTap: () => Navigator.pop(context, preset),
            ),
        ],
      ],
    );
  }
}
