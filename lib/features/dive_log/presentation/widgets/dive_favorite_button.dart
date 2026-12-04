import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(DiveFavoriteButton);

/// The heart on a locked dive page's bar and the list pane's header. A tap
/// saves the favourite at once, without unlocking the dive (issue #5298):
/// the favourite sorts and filters the diver's log and is not part of the
/// record a sitting guards. While the dive is unlocked the header card's
/// editor sets it instead, saved with the sitting.
class DiveFavoriteButton extends ConsumerWidget {
  const DiveFavoriteButton({
    super.key,
    required this.diveId,
    required this.isFavorite,
    this.compact = false,
  });

  final String diveId;
  final bool isFavorite;

  /// A smaller heart and a compact hit box, for the pane's header row.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return IconButton(
      icon: Icon(
        isFavorite ? Icons.favorite : Icons.favorite_border,
        color: isFavorite ? AppColors.favorite : null,
        size: compact ? 20 : null,
      ),
      visualDensity: compact ? VisualDensity.compact : null,
      tooltip: isFavorite
          ? l10n.diveLog_detail_tooltip_removeFromFavorites
          : l10n.diveLog_detail_tooltip_addToFavorites,
      onPressed: () => _save(context, ref),
    );
  }

  /// Saves the flipped favourite; a write that fails is logged and the
  /// diver is told, since the heart then stays as it was.
  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = context.l10n.recordEdit_saveFailed;
    try {
      await ref
          .read(paginatedDiveListProvider.notifier)
          .setFavorite(diveId, !isFavorite);
    } catch (e, stackTrace) {
      _log.error('Failed to set favourite', error: e, stackTrace: stackTrace);
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }
}
