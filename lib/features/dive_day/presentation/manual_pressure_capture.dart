import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_day/data/manual_pressure_observation_repository.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/l10n/l10n_extension.dart';

typedef _CylinderChoice = ({
  String dive,
  String tank,
  String label,
  String role,
  double oxygen,
  double helium,
});

Future<void> showManualPressureCapture(
  BuildContext context,
  WidgetRef ref, {
  String? boundary,
}) async {
  final diverId = ref.read(currentDiverIdProvider);
  if (diverId == null) return;
  final observedAt = DateTime.now().toUtc();
  double? pressure;
  String? change;
  _CylinderChoice? selected;
  final repository = ref.read(diveRepositoryProvider);

  final formatter = ref.read(unitFormatterProvider);
  final value = await showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s16,
            Spacing.s16,
            MediaQuery.viewInsetsOf(context).bottom + Spacing.s16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Record pressure',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: Spacing.s8),
              const Text(
                'The original measurement time is saved with this reading.',
              ),
              const SizedBox(height: Spacing.s16),
              TextButton.icon(
                icon: const Icon(Icons.scuba_diving),
                label: Text(selected?.label ?? 'Choose draft cylinder'),
                onPressed: () async {
                  final drafts = await repository.getDraftDives(
                    diverId: diverId,
                  );
                  if (!context.mounted) return;
                  final choice = await showDialog<_CylinderChoice>(
                    context: context,
                    builder: (dialog) => SimpleDialog(
                      title: const Text('Draft cylinders'),
                      children: [
                        SimpleDialogOption(
                          onPressed: () => Navigator.pop(dialog, (
                            dive: '',
                            tank: '',
                            label: '',
                            role: '',
                            oxygen: 0.0,
                            helium: 0.0,
                          )),
                          child: const Text('Quick reading'),
                        ),
                        for (final draft in drafts)
                          for (final (i, tank) in draft.tanks.indexed)
                            if (tank.role != TankRole.surfaceSupply)
                              Builder(
                                builder: (context) {
                                  final label =
                                      '${formatter.formatDateTime(draft.dateTime)} · ${draft.name ?? draft.site?.name ?? draft.id} · #${i + 1} ${tank.name ?? tank.role.name} · ${tank.role.name} · ${tank.gasMix.name}';
                                  return SimpleDialogOption(
                                    onPressed: () => Navigator.pop(dialog, (
                                      dive: draft.id,
                                      tank: tank.id,
                                      label: label,
                                      role: tank.role.name,
                                      oxygen: tank.gasMix.o2,
                                      helium: tank.gasMix.he,
                                    )),
                                    child: Text(label),
                                  );
                                },
                              ),
                      ],
                    ),
                  );
                  if (choice != null && context.mounted) {
                    refresh(
                      () => selected = choice.tank.isEmpty ? null : choice,
                    );
                  }
                },
              ),
              TextField(
                onChanged: (text) => refresh(() {
                  pressure = switch (readNumber(text, allowNegative: false)) {
                    NumberValue(:final value) when value.isFinite =>
                      formatter.pressureToBar(value),
                    _ => null,
                  };
                }),
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Pressure (${formatter.pressureSymbol})',
                  suffixText: formatter.pressureSymbol,
                ),
              ),
              Wrap(
                children: [
                  for (final event in ['fill', 'swap'])
                    ChoiceChip(
                      label: Text(
                        event == 'fill' ? 'After fill' : 'After swap',
                      ),
                      selected: change == event,
                      onSelected: (enabled) => refresh(() {
                        change = enabled ? event : null;
                        if (enabled) boundary = 'start';
                      }),
                    ),
                  for (final endpoint in ['start', 'end'])
                    ChoiceChip(
                      label: Text(
                        endpoint == 'start'
                            ? context.l10n.diveLog_tank_label_startPressure
                            : context.l10n.diveLog_tank_label_endPressure,
                      ),
                      selected: boundary == endpoint,
                      onSelected: (v) => refresh(() {
                        boundary = v ? endpoint : null;
                        if (boundary != "start") change = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: Spacing.s16),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(context.l10n.common_action_cancel),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      onPressed:
                          pressure == null ||
                              (selected != null && boundary == null)
                          ? null
                          : () => Navigator.pop(context, pressure),
                      child: Text(context.l10n.common_action_save),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (value == null ||
      !context.mounted ||
      ref.read(currentDiverIdProvider) != diverId) {
    return;
  }
  try {
    await ManualPressureObservationRepository().create(
      draftId: selected?.dive,
      tankId: selected?.tank,
      cylinderLabel: selected?.label,
      cylinderRole: selected?.role,
      expectedOxygen: selected?.oxygen,
      expectedHelium: selected?.helium,
      context: change,
      pressureBar: value,
      observedAt: observedAt,
      boundary: boundary,
      diverId: diverId,
    );
  } on StateError {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.diveDay_saveFailed)));
    }
  }
}
