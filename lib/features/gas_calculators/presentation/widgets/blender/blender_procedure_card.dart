import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/presentation/utils/write_fill_to_tag.dart';
import 'package:submersion/features/cylinder_passports/presentation/widgets/log_fill_sheet.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_cylinder_picker.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_error_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_formatting.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_step_table.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(BlenderProcedureCard);

/// The fill procedure, or the reason there is not one.
///
/// Each line names the gas, the bar it delivers, the pressure to stop at, and
/// what is in the cylinder afterwards. The bar delivered is what issue #936
/// asked for and what a fill station meters; the build this replaces reported
/// a surface volume in litres instead, which is not a quantity anyone can read
/// off a gauge.
class BlenderProcedureCard extends ConsumerWidget {
  const BlenderProcedureCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final outcome = ref.watch(blenderResultProvider);
    final units = ref.watch(unitFormatterProvider);
    final decimals = pressureDecimalsFor(units.settings.pressureUnit);

    if (outcome.error != null) {
      return BlenderErrorCard(
        text: blendErrorText(
          context.l10n,
          units,
          outcome.error!,
          drainToBar: outcome.drainToBar,
        ),
      );
    }

    final result = outcome.result!;
    final fillTemp = ref.watch(blenderFillTempProvider);
    final settledTemp = ref.watch(blenderSettledTempProvider);

    return Card(
      color: colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.gasCalculators_blender_procedure,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 4),
            _temperatureSummary(context, units, fillTemp, settledTemp),
            const SizedBox(height: 12),
            BlenderStepTable(
              steps: result.steps,
              units: units,
              decimals: decimals,
            ),
            // Only worth saying when the two temperatures differ. At equal
            // temperatures the last step already reads the target, and a
            // "settles to" line would restate it.
            if (fillTemp != settledTemp) ...[
              const Divider(height: 24),
              Text(
                context.l10n.gasCalculators_blender_settlesTo(
                  units.formatPressure(
                    result.settledPressureBar,
                    decimals: decimals,
                  ),
                  units.formatTemperature(settledTemp, decimals: 0),
                ),
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
            ],
            if (offersLogbookChanges)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('blender-log-fill'),
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: Text(context.l10n.gasCalculators_blender_logFill),
                  onPressed: () => _logFill(context, ref),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Log this fill (spec section 11): the blend, prefilled into the fill
  /// sheet of the cylinder the diver picks, then offered to its tag.
  Future<void> _logFill(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final String passportId;
    final EquipmentItem? tank;
    try {
      tank = await showBlenderCylinderPicker(context, ref);
      if (tank == null || !context.mounted) return;
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      passportId = await ref
          .read(cylinderPassportRepositoryProvider)
          .ensurePassportId(tank.id, diverId: diverId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to pick a cylinder for a blend',
        error: e,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.gasCalculators_blender_cylinderFailed)),
      );
      return;
    }
    if (!context.mounted) return;
    final saved = await showLogFillSheet(
      context,
      passportId: passportId,
      equipmentId: tank.id,
      initialMix: ref.read(blenderTargetMixProvider),
      initialPressureBar: ref.read(blenderTargetPressureProvider),
      initialTemperatureC: ref.read(blenderSettledTempProvider),
      mixFromPlan: true,
    );
    if (saved == null || !context.mounted) return;
    await offerWriteFillsToTags(context, ref, saved, equipmentId: tank.id);
  }

  /// The fill and settled temperatures set on the settings page, read-only
  /// here so a diver working the calculator does not have to open settings to
  /// see what they configured. Moved under this card's title, next to the
  /// procedure it conditions (issue #44 follow-up); both temperatures show
  /// unconditionally now, since a fill station cares what the cylinder settles
  /// to even when it happens to match the fill temperature today.
  ///
  /// Wraps onto two lines with [Wrap] rather than one `Text` with
  /// `overflow: ellipsis`: a phone-width card cannot fit both readings on
  /// one line, and the single-line version clipped "Ruhetemperatur" off
  /// entirely instead of just losing the middot separator (issue #1876
  /// follow-up).
  Widget _temperatureSummary(
    BuildContext context,
    UnitFormatter units,
    double fillTemp,
    double settledTemp,
  ) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onPrimaryContainer,
    );
    return Wrap(
      key: const Key('blender-temperature-summary'),
      children: [
        Text(
          '${context.l10n.gasCalculators_blender_fillTemp}: '
          '${units.formatTemperature(fillTemp, decimals: 0)}',
          style: style,
        ),
        Text('  ·  ', style: style),
        Text(
          '${context.l10n.gasCalculators_blender_settledTemp}: '
          '${units.formatTemperature(settledTemp, decimals: 0)}',
          style: style,
        ),
      ],
    );
  }
}
