import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_texture.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Depth colours of the lake map, from the same stops the terrain uses,
/// labelled in the diver's depth unit. [deepestMeters] is the depth of the
/// deepest colour, when the diver's appearance stretches the ramp; [bands]
/// is the number of flat steps of a banded ramp, 0 for a smooth one.
class LakeMapLegend extends ConsumerWidget {
  const LakeMapLegend({super.key, this.deepestMeters, this.bands = 0});

  final double? deepestMeters;
  final int bands;

  /// Height of the colour bar: tall enough to tell the six stops apart, short
  /// enough to leave a phone's map free. Very large text makes it taller.
  static const double _barHeight = 120;
  static const double _barWidth = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelSmall;
    final deepest = deepestMeters ?? lakeDepthRamp.last.$1;
    return Container(
      key: const ValueKey('lakeMapLegend'),
      padding: const EdgeInsets.all(Spacing.s8),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(Radii.r6),
      ),
      // The labels set the height, and the bar follows them.
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.r2),
              child: SizedBox(
                width: _barWidth,
                child: bands > 0 ? _steps() : _gradient(),
              ),
            ),
            const SizedBox(width: Spacing.s6),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _barHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(units.formatDepth(0, decimals: 0), style: labelStyle),
                  Text(
                    units.formatDepth(deepest / 2, decimals: 0),
                    style: labelStyle,
                  ),
                  Text(
                    context.l10n.lakeMap_legend_deeper(
                      units.formatDepth(deepest, decimals: 0),
                    ),
                    style: labelStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The smooth ramp. A stretched one keeps its colours at the same share of
  /// the bar.
  Widget _gradient() {
    final stock = lakeDepthRamp.last.$1;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final (_, r, g, b) in lakeDepthRamp)
              Color.from(alpha: 1, red: r, green: g, blue: b),
          ],
          stops: [for (final (d, _, _, _) in lakeDepthRamp) d / stock],
        ),
      ),
    );
  }

  /// The banded ramp: each step in the ramp's colour at its middle, as the
  /// terrain material draws it (`RampSrgb` in `lake_terrain.fmat`).
  Widget _steps() {
    final stock = lakeDepthRamp.last.$1;
    return Column(
      key: const ValueKey('lakeMapLegendBands'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < bands; i++)
          Expanded(
            child: ColoredBox(color: _rampColor((i + 0.5) / bands * stock)),
          ),
      ],
    );
  }

  static Color _rampColor(double depth) {
    final (r, g, b) = lakeRampSrgb(depth);
    return Color.from(alpha: 1, red: r, green: g, blue: b);
  }
}
