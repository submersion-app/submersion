import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A thin progress bar while [photos] first loads and the reason when it
/// fails; the photos themselves show elsewhere.
class ImmichLoadState extends ConsumerWidget {
  const ImmichLoadState({super.key, required this.photos});

  final ProviderListenable<AsyncValue<List<MediaItem>?>> photos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(photos)) {
      AsyncError(:final error) => Padding(
        padding: const EdgeInsets.only(top: Spacing.s8),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 16),
            const SizedBox(width: Spacing.s8),
            Expanded(
              child: Text(
                context.l10n.media_immich_failed(
                  immichErrorText(context.l10n, error),
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
      AsyncLoading(hasValue: false) => const Padding(
        padding: EdgeInsets.only(top: Spacing.s8),
        child: LinearProgressIndicator(),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

/// [error] from the Immich client in the user's words.
String immichErrorText(AppLocalizations l10n, Object error) => switch (error) {
  ImmichException(error: ImmichError.unreachable) =>
    l10n.media_immich_error_unreachable,
  ImmichException(error: ImmichError.keyRejected) =>
    l10n.media_immich_error_keyRejected,
  ImmichException(error: ImmichError.tooOld) => l10n.media_immich_error_tooOld,
  ImmichException(error: ImmichError.status, :final statusCode?) =>
    l10n.media_immich_error_status(statusCode),
  _ => l10n.media_immich_error_badAnswer,
};
