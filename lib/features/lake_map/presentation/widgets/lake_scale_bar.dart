import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/domain/services/scale_bar.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The scale of the lake's chart view (issue #6205): a bar with the distance
/// it covers, a round number in the diver's distance unit. [metersPerPixel]
/// is null while there is no chart to measure.
class LakeScaleBar extends ConsumerWidget {
  const LakeScaleBar({super.key, required this.metersPerPixel});

  final ValueListenable<double?> metersPerPixel;

  /// The longest the bar gets.
  static const double maxWidth = 100;
  static const double _tick = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = ref.watch(settingsProvider.select((s) => s.distanceUnit));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ValueListenableBuilder<double?>(
      valueListenable: metersPerPixel,
      builder: (context, scale, _) {
        final step = scale == null
            ? null
            : scaleBarStep(scale * maxWidth, unit);
        if (scale == null || step == null) return const SizedBox.shrink();
        final side = BorderSide(color: scheme.onSurface, width: 2);
        return Container(
          key: const ValueKey('lakeScaleBar'),
          padding: const EdgeInsets.all(Spacing.s8),
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(Radii.r6),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(step.label, style: theme.textTheme.labelSmall),
              Container(
                key: const ValueKey('lakeScaleBarLine'),
                width: step.meters / scale,
                height: _tick,
                decoration: BoxDecoration(
                  border: Border(left: side, right: side, bottom: side),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
