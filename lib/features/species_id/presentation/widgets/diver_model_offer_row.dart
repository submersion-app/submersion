import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_downloader.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_model_controller.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The diver model a republish of the installed pack adds, offered on the
/// Marine life page with its size (issue #5887): downloaded only when the
/// diver asks, with its progress, and offered again after a failure.
class DiverModelOfferRow extends ConsumerWidget {
  const DiverModelOfferRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(diverModelControllerProvider);
    if (state is DiverModelNotOffered) return const SizedBox.shrink();
    final l10n = context.l10n;
    final controller = ref.read(diverModelControllerProvider.notifier);
    return Column(
      key: const ValueKey('diver_model_offer'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.person_search_outlined),
          title: Text(l10n.settings_speciesId_diverModel),
          subtitle: Text(_status(l10n, state)),
        ),
        if (state case DiverModelDownloading(:final received, :final total))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(
              value: total == 0 ? null : received / total,
            ),
          )
        // Past the point Cancel can stop it: no measure, and no button.
        else if (state is DiverModelInstalling)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: switch (state) {
              DiverModelDownloading() => OutlinedButton(
                key: const ValueKey('diver_model_cancel'),
                onPressed: controller.cancel,
                child: Text(l10n.common_action_cancel),
              ),
              DiverModelFailed() => FilledButton(
                key: const ValueKey('diver_model_retry'),
                onPressed: controller.download,
                child: Text(l10n.common_action_tryAgain),
              ),
              DiverModelOffered(:final bytes) => FilledButton(
                key: const ValueKey('diver_model_download'),
                onPressed: controller.download,
                child: Text(
                  l10n.settings_speciesId_download(formatBytes(bytes)),
                ),
              ),
              DiverModelInstalling() ||
              DiverModelNotOffered() => const SizedBox.shrink(),
            },
          ),
        ),
      ],
    );
  }

  static String _status(AppLocalizations l10n, DiverModelState state) =>
      switch (state) {
        DiverModelDownloading(:final received, :final total) =>
          l10n.settings_speciesId_downloading(
            total == 0 ? 0 : (received * 100 / total).floor(),
          ),
        DiverModelInstalling() => l10n.settings_speciesId_installing,
        DiverModelFailed(reason: PackDownloadFailure.storage) =>
          l10n.settings_speciesId_downloadNoSpace,
        DiverModelFailed() => l10n.settings_speciesId_downloadFailed,
        _ => l10n.settings_speciesId_diverModelOffer,
      };
}
