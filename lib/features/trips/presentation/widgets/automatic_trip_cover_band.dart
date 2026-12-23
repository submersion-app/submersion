import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/widgets/cover_editor.dart';
import 'package:submersion/features/trips/presentation/providers/shown_trip_cover.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The automatic photo in a trip's unlocked header, over a line saying it
/// was not chosen (issue #6062). Nothing at all when the trip shows none.
class AutomaticTripCoverBand extends ConsumerWidget {
  const AutomaticTripCoverBand({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = watchAutomaticTripCover(ref, tripId);
    if (item == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        HeaderCoverBand(
          item: item,
          onImageFailed: () => markTripCoverFailed(ref, tripId, item),
        ),
        const SizedBox(height: Spacing.s4),
        Text(
          context.l10n.media_cover_automatic,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Spacing.s8),
      ],
    );
  }
}
