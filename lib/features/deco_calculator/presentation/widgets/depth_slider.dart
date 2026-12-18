import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/deco_calculator/presentation/providers/deco_calculator_providers.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Slider for adjusting dive depth (0-60m / 0-200ft).
class DepthSlider extends ConsumerWidget {
  const DepthSlider({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final depth = ref.watch(calcDepthProvider); // Stored in meters
    final units = ref.watch(unitFormatterProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // Unit conversion
    final isMetric = units.settings.depthUnit == DepthUnit.meters;
    final depthSymbol = units.depthSymbol;
    final displayDepth = units.convertDepth(depth);
    const minDisplay = 0.0;
    final maxDisplay = units.convertDepth(60);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.straighten,
                    size: 20,
                    color: colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  context.l10n.decoCalculator_field_depth,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                '${displayDepth.toStringAsFixed(0)} $depthSymbol',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: colorScheme.primary,
            inactiveTrackColor: colorScheme.surfaceContainerHighest,
            thumbColor: colorScheme.primary,
            overlayColor: colorScheme.primary.withValues(alpha: 0.12),
          ),
          child: Semantics(
            label: context.l10n.decoCalculator_depthSemantics(
              displayDepth.toStringAsFixed(0),
              depthSymbol,
            ),
            child: Slider(
              value: displayDepth,
              min: minDisplay,
              max: maxDisplay,
              divisions: isMetric ? 60 : 200,
              onChanged: AppHaptics.of(context).slider(
                (value) {
                  // Convert back to meters for storage
                  ref.read(calcDepthProvider.notifier).state = units
                      .depthToMeters(value);
                },
                min: minDisplay,
                max: maxDisplay,
                stepped: true,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '0$depthSymbol',
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                '${maxDisplay.toStringAsFixed(0)}$depthSymbol',
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
