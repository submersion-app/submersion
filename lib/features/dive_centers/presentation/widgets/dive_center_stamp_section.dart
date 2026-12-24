import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/stamp_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The dive center page's Stamp card (issue #6013): the center's stamp on
/// its paper, or, while there is none and the card is shown anyway, what
/// the card is for.
class DiveCenterStampSection extends StatelessWidget {
  const DiveCenterStampSection({super.key, required this.center, this.pencil});

  final DiveCenter center;

  /// The card's pencil.
  final Widget? pencil;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final stamp = drawableStamp(center.stampSvg);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.diveCenters_field_stamp,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              ?pencil,
            ],
          ),
          const SizedBox(height: Spacing.s8),
          if (stamp != null)
            StampView(stamp: stamp)
          else
            Text(
              l10n.diveCenters_stamp_emptyHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
