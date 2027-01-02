import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver_health_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_weight_entry_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/body_weight_entry_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Dated body-weight history for the active diver (weight prediction v104):
/// a list of measurements with add/delete. Deleting asks first.
class BodyWeightEditPage extends ConsumerWidget {
  const BodyWeightEditPage({super.key});

  Future<void> _addEntry(BuildContext context, WidgetRef ref) async {
    // Read before asking: the page may be gone by the time the diver saves.
    final repository = ref.read(diverWeightEntryRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final draft = await showBodyWeightEntryDialog(context);
    if (draft == null) return;
    final diverId = await container.read(
      validatedCurrentDiverIdProvider.future,
    );
    if (diverId == null) return;

    await repository.createEntry(
      DiverWeightEntry(
        id: '',
        diverId: diverId,
        measuredAt: draft.measuredAt,
        weightKg: draft.weightKg,
        heightCm: draft.heightCm,
        bodyFatPercent: draft.bodyFatPercent,
        createdAt: draft.measuredAt,
        updatedAt: draft.measuredAt,
      ),
    );
    container.invalidate(diverWeightEntriesProvider);
  }

  /// Deletes [entry] once the diver has said so (issue #4527, phase 4,
  /// decision 1): a deleted measurement cannot be brought back.
  Future<void> _deleteEntry(
    BuildContext context,
    WidgetRef ref,
    UnitFormatter units,
    DiverWeightEntry entry,
  ) async {
    final l10n = context.l10n;
    // Read before asking: the page may be gone by the time the diver answers.
    final repository = ref.read(diverWeightEntryRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: Text(l10n.bodyWeight_deleteConfirmTitle),
          content: Text(
            l10n.bodyWeight_deleteConfirmBody(
              units.formatWeight(entry.weightKg),
              units.formatDate(entry.measuredAt),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.common_action_cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.common_action_delete),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await repository.deleteEntry(entry.id);
    container.invalidate(diverWeightEntriesProvider);
  }

  /// The date, then whichever of height and body fat the entry carries.
  static String _subtitle(
    BuildContext context,
    UnitFormatter units,
    DiverWeightEntry entry,
  ) {
    final bodyFat = entry.bodyFatPercent;
    return [
      units.formatDate(entry.measuredAt),
      if (entry.heightCm != null) units.formatHeight(entry.heightCm),
      if (bodyFat != null)
        context.l10n.bodyWeight_bodyFatValue(formatRoundedForInput(bodyFat, 1)),
    ].join(' · ');
  }

  static String _healthMeasurementTitle(
    BuildContext context,
    UnitFormatter units,
    DiverHealthMeasurement measurement,
  ) {
    final value = switch (measurement.type) {
      HealthBodyMeasurementType.bodyMass => units.formatWeight(
        measurement.value,
      ),
      HealthBodyMeasurementType.bodyFatPercentage =>
        '${formatRoundedForInput(measurement.value, 1)}%',
      HealthBodyMeasurementType.height => units.formatHeight(measurement.value),
      HealthBodyMeasurementType.leanBodyMass => units.formatWeight(
        measurement.value,
      ),
    };
    return switch (measurement.type) {
      HealthBodyMeasurementType.bodyMass =>
        context.l10n.bodyWeight_healthMeasurement_bodyMass(value),
      HealthBodyMeasurementType.bodyFatPercentage =>
        context.l10n.bodyWeight_healthMeasurement_bodyFat(value),
      HealthBodyMeasurementType.height =>
        context.l10n.bodyWeight_healthMeasurement_height(value),
      HealthBodyMeasurementType.leanBodyMass =>
        context.l10n.bodyWeight_healthMeasurement_leanMass(value),
    };
  }

  static Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _history(
    BuildContext context,
    WidgetRef ref,
    UnitFormatter units,
    List<DiverWeightEntry> manual,
    List<DiverHealthMeasurement> imported,
  ) {
    if (manual.isEmpty && imported.isEmpty) {
      return Center(child: Text(context.l10n.diverProfile_bodyWeight_empty));
    }
    final manualHeader = manual.isEmpty ? 0 : 1;
    final importedHeader = imported.isEmpty ? 0 : 1;
    final importedStart = manualHeader + manual.length;
    return ListView.builder(
      itemCount:
          manualHeader + manual.length + importedHeader + imported.length,
      itemBuilder: (context, index) {
        if (manual.isNotEmpty && index == 0) {
          return _sectionTitle(
            context,
            context.l10n.diverProfile_bodyWeight_title,
          );
        }
        if (index >= manualHeader && index < importedStart) {
          final entry = manual[index - manualHeader];
          return ListTile(
            leading: const Icon(Icons.monitor_weight),
            title: Text(units.formatWeight(entry.weightKg)),
            subtitle: Text(_subtitle(context, units, entry)),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: context.l10n.bodyWeight_deleteTooltip,
              onPressed: () => _deleteEntry(context, ref, units, entry),
            ),
          );
        }
        if (imported.isNotEmpty && index == importedStart) {
          return _sectionTitle(
            context,
            context.l10n.bodyWeight_healthHistory_title,
          );
        }
        final measurement = imported[index - importedStart - importedHeader];
        return ListTile(
          leading: const Icon(Icons.health_and_safety_outlined),
          title: Text(_healthMeasurementTitle(context, units, measurement)),
          subtitle: Text(
            '${units.formatDate(measurement.measuredAt)} · '
            '${context.l10n.bodyWeight_healthMeasurement_source(measurement.sourceName)}',
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entriesAsync = ref.watch(diverWeightEntriesProvider);
    final importedAsync = ref.watch(diverHealthMeasurementsProvider);
    final units = ref.watch(unitFormatterProvider);

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.diverProfile_bodyWeight_title)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addEntry(context, ref),
        icon: const Icon(Icons.add),
        label: Text(context.l10n.bodyWeight_addEntry),
      ),
      body: entriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (entries) => importedAsync.when(
          loading: () => _history(context, ref, units, entries, const []),
          error: (_, _) => _history(context, ref, units, entries, const []),
          data: (imported) => _history(context, ref, units, entries, imported),
        ),
      ),
    );
  }
}
