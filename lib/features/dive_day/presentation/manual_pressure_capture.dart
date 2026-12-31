import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_day/data/manual_pressure_observation_repository.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/l10n/l10n_extension.dart';

Future<void> showManualPressureCapture(
  BuildContext context,
  WidgetRef ref, {
  String? boundary,
}) async {
  final diverId = ref.read(currentDiverIdProvider);
  if (diverId == null) return;
  final observedAt = DateTime.now().toUtc();
  double? pressure;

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
                  for (final endpoint in ['start', 'end'])
                    ChoiceChip(
                      label: Text(
                        endpoint == 'start'
                            ? context.l10n.diveLog_tank_label_startPressure
                            : context.l10n.diveLog_tank_label_endPressure,
                      ),
                      selected: boundary == endpoint,
                      onSelected: (v) =>
                          refresh(() => boundary = v ? endpoint : null),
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
                      onPressed: pressure == null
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
  await ManualPressureObservationRepository().create(
    pressureBar: value,
    observedAt: observedAt,
    boundary: boundary,
    diverId: diverId,
  );
}
