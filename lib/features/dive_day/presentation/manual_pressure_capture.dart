import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_day/data/manual_pressure_observation_repository.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

Future<void> showManualPressureCapture(
  BuildContext context,
  WidgetRef ref,
) async {
  final controller = TextEditingController();
  final formatter = ref.read(unitFormatterProvider);
  final value = await showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    builder: (context) => Padding(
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
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Pressure (${formatter.pressureSymbol})',
              suffixText: formatter.pressureSymbol,
            ),
          ),
          const SizedBox(height: Spacing.s16),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Discard'),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    final entered = double.tryParse(controller.text.trim());
                    if (entered == null || entered < 0) return;
                    Navigator.pop(context, formatter.pressureToBar(entered));
                  },
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  if (value == null || !context.mounted) return;
  await ManualPressureObservationRepository().create(
    pressureBar: value,
    observedAt: DateTime.now().toUtc(),
    diverId: ref.read(currentDiverIdProvider),
  );
}
