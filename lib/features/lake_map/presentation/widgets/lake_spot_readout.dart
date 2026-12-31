import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The depth and coordinates of a [spot] of a lake's terrain (issue #6220),
/// or its height above the water on land, in the diver's units and
/// coordinate notation.
class LakeSpotReadout extends ConsumerWidget {
  const LakeSpotReadout({
    super.key,
    required this.spot,
    this.onClose,
    this.onMeasure,
  });

  final LakeSpot spot;

  /// Null for a read-out that goes away by itself.
  final VoidCallback? onClose;

  /// Starts a measurement at [spot] (issue #6221); null leaves that out.
  final VoidCallback? onMeasure;

  static const double _maxWidth = 260;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final close = onClose, measure = onMeasure;
    final height = spot.elevationMeters.abs();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _maxWidth),
      child: Material(
        color: scheme.surface.withValues(alpha: 0.92),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.r8),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: Spacing.s12,
                  end: Spacing.s12,
                  top: Spacing.s8,
                  bottom: Spacing.s8,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      spot.aboveWater
                          ? l10n.lakeMap_spot_aboveWater(
                              units.formatAltitude(height),
                            )
                          : units.formatDepth(height),
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      units.formatCoordinates(spot.latitude, spot.longitude),
                      style: theme.textTheme.labelSmall,
                    ),
                    if (measure != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        icon: const Icon(Icons.straighten),
                        label: Text(l10n.lakeMap_measure_fromHere),
                        onPressed: measure,
                      ),
                  ],
                ),
              ),
            ),
            if (close != null)
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: l10n.lakeMap_spot_close,
                onPressed: close,
              ),
          ],
        ),
      ),
    );
  }
}
