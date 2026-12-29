import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_section_helpers.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_downloader.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_download_prompt_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_pack_controller.dart';
import 'package:submersion/features/species_id/presentation/widgets/diver_model_offer_row.dart';
import 'package:submersion/features/species_id/presentation/widgets/naming_level_section.dart';
import 'package:submersion/features/species_id/presentation/widgets/auto_apply_settings_section.dart';
import 'package:submersion/features/species_id/presentation/widgets/box_limit_section.dart';
import 'package:submersion/features/species_id/presentation/widgets/scan_quality_section.dart';
import 'package:submersion/features/species_id/presentation/widgets/find_species_batch_flow.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_progress_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/theme/spacing.dart';

/// Settings for marine life identification (issue #4668): the optional
/// model download, whether photos are analysed as they are opened, and the
/// suggestions kept on this device.
class MarineLifeIdentificationPage extends ConsumerStatefulWidget {
  const MarineLifeIdentificationPage({super.key});

  @override
  ConsumerState<MarineLifeIdentificationPage> createState() =>
      _MarineLifeIdentificationPageState();
}

class _MarineLifeIdentificationPageState
    extends ConsumerState<MarineLifeIdentificationPage> {
  @override
  void initState() {
    super.initState();
    // A page underneath, such as Photos & videos, may still hold the last
    // ffmpeg answer (#5195): look again then. Otherwise this page's own
    // first watch looks.
    final heldBelow = ref.exists(linuxFfmpegCheckProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(speciesPackControllerProvider.notifier).refresh();
      if (heldBelow) ref.invalidate(linuxFfmpegCheckProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(speciesPackControllerProvider);
    final controller = ref.read(speciesPackControllerProvider.notifier);
    final count = ref.watch(identificationCountProvider).value;
    final cropBytes = ref.watch(identificationCropBytesProvider).value;
    final credits = controller.credits;
    // Linux scans videos only with ffmpeg (#5195), and most cameras' videos
    // only with the full one: looked for on each open, and the page rebuilds
    // with the answer.
    final needsFullFfmpeg =
        ref.watch(linuxFfmpegCheckProvider).value == false &&
        ref.watch(isLinuxPlatformProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_speciesId_title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              visionVideoRuns(defaultTargetPlatform)
                  ? l10n.settings_speciesId_intro
                  : l10n.settings_speciesId_introPhotos,
            ),
          ),
          if (needsFullFfmpeg)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                0,
                Spacing.s16,
                Spacing.s8,
              ),
              child: Text(
                l10n.settings_speciesId_linuxFfmpegHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ListTile(
            leading: const Icon(Icons.memory_outlined),
            title: Text(l10n.settings_speciesId_model),
            subtitle: Text(_status(l10n, state)),
          ),
          if (state case PackDownloading(:final received, :final total))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(
                value: total == 0 ? null : received / total,
              ),
            ),
          if (state is PackInstalling)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _actions(context, l10n, state, controller),
            ),
          ),
          // The diver model a republish adds, when there is one (#5887).
          const DiverModelOfferRow(),
          const Divider(),
          SwitchListTile(
            key: const ValueKey('species_id_toggle'),
            title: Text(
              visionVideoRuns(defaultTargetPlatform)
                  ? l10n.settings_speciesId_toggle
                  : l10n.settings_speciesId_togglePhotos,
            ),
            value: ref.watch(identifyFishOnOpenProvider),
            onChanged: (value) =>
                ref.read(identifyFishOnOpenProvider.notifier).setEnabled(value),
          ),
          const NamingLevelSection(),
          const BoxLimitSection(),
          if (visionVideoRuns(defaultTargetPlatform))
            const ScanQualitySection(),
          const AutoApplySettingsSection(),
          // Find species over the whole logbook, and its progress (issue
          // #5127), once a model is here to look with.
          if (ref.watch(speciesBatchAvailableProvider)) ...[
            const Divider(),
            if (ref.watch(speciesBatchProgressProvider) == null)
              ListTile(
                key: const ValueKey('species_id_find_all'),
                leading: const Icon(Icons.travel_explore_outlined),
                title: Text(l10n.speciesBatch_findInLogbook),
                subtitle: Text(l10n.speciesBatch_findInLogbookSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => findSpeciesInLogbook(context),
              )
            else
              const SpeciesBatchProgressCard(
                margin: EdgeInsets.symmetric(
                  horizontal: Spacing.s16,
                  vertical: Spacing.s8,
                ),
              ),
            const Divider(),
          ],
          ListTile(
            title: Text(l10n.settings_speciesId_kept),
            subtitle: Text(
              l10n.settings_speciesId_keptValue(
                count ?? 0,
                formatBytes(cropBytes ?? 0),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const ValueKey('species_id_clear'),
                onPressed: (count ?? 0) == 0 && (cropBytes ?? 0) == 0
                    ? null
                    : () => _confirmClear(context),
                child: Text(l10n.settings_speciesId_clear),
              ),
            ),
          ),
          if (credits.isNotEmpty) ...[
            const SizedBox(height: 8),
            ListTile(
              key: const ValueKey('species_id_credits'),
              title: Text(l10n.settings_speciesId_credits),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _showCredits(context),
            ),
          ],
        ],
      ),
    );
  }

  String _status(AppLocalizations l10n, SpeciesPackState state) =>
      switch (state) {
        PackChecking() => '',
        PackUnsupported(reason: VisionAvailability.deviceNotEligible) =>
          l10n.settings_speciesId_notEligible,
        PackUnsupported() => l10n.settings_speciesId_unsupported,
        PackNotPublished() => l10n.settings_speciesId_modelNotAvailable,
        PackNotForThisDevice() => l10n.settings_speciesId_modelNotForDevice,
        PackNeedsAppUpdate() => l10n.settings_speciesId_needsAppUpdate,
        PackNotInstalled() => l10n.settings_speciesId_modelNotDownloaded,
        PackDownloading(:final received, :final total) =>
          l10n.settings_speciesId_downloading(
            total == 0 ? 0 : (received * 100 / total).floor(),
          ),
        PackInstalling() => l10n.settings_speciesId_installing,
        PackInstalled(:final version) => l10n.settings_speciesId_modelInstalled(
          version,
        ),
        PackFailed(reason: PackDownloadFailure.storage) =>
          l10n.settings_speciesId_downloadNoSpace,
        PackFailed(reason: PackDownloadFailure.unsupportedFormat) =>
          l10n.settings_speciesId_needsAppUpdate,
        // The check could not reach the server: nothing was downloading
        // (issue #5477).
        PackFailed(bytes: 0, reason: PackDownloadFailure.network) =>
          l10n.settings_speciesId_checkFailed,
        PackFailed() => l10n.settings_speciesId_downloadFailed,
      };

  List<Widget> _actions(
    BuildContext context,
    AppLocalizations l10n,
    SpeciesPackState state,
    SpeciesPackController controller,
  ) => switch (state) {
    PackNotInstalled(:final bytes, :final resumable) => [
      FilledButton(
        key: const ValueKey('species_id_download'),
        onPressed: () => _confirmDownload(context, bytes),
        child: Text(
          resumable
              ? l10n.settings_speciesId_resume(formatBytes(bytes))
              : l10n.settings_speciesId_download(formatBytes(bytes)),
        ),
      ),
    ],
    // The check itself failed: nothing is known to download yet.
    PackFailed(bytes: 0, :final reason)
        when reason != PackDownloadFailure.unsupportedFormat =>
      [
        FilledButton(
          key: const ValueKey('species_id_retry'),
          onPressed: controller.refresh,
          child: Text(l10n.common_action_tryAgain),
        ),
      ],
    PackFailed(:final bytes, :final reason)
        when reason != PackDownloadFailure.unsupportedFormat =>
      [
        FilledButton(
          key: const ValueKey('species_id_download'),
          onPressed: () => controller.download(),
          child: Text(l10n.settings_speciesId_resume(formatBytes(bytes))),
        ),
      ],
    PackDownloading() => [
      OutlinedButton(
        key: const ValueKey('species_id_cancel'),
        onPressed: controller.cancel,
        child: Text(l10n.common_action_cancel),
      ),
    ],
    PackInstalled(:final updateBytes, :final bytes) => [
      if (updateBytes != null)
        FilledButton(
          key: const ValueKey('species_id_update'),
          onPressed: () => _confirmDownload(context, updateBytes),
          child: Text(l10n.settings_speciesId_update(formatBytes(updateBytes))),
        ),
      OutlinedButton(
        key: const ValueKey('species_id_remove'),
        onPressed: () => _confirmRemove(context, bytes),
        child: Text(l10n.settings_speciesId_remove),
      ),
    ],
    _ => const [],
  };

  Future<void> _confirmDownload(BuildContext context, int bytes) async {
    final l10n = context.l10n;
    final size = formatBytes(bytes);
    final fetchesEngine = await ref
        .read(speciesPackControllerProvider.notifier)
        .downloadFetchesHardwareEngine();
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settings_speciesId_downloadConfirmTitle),
        content: Text(
          fetchesEngine
              ? l10n.settings_speciesId_downloadConfirmBodyHardware(size)
              : l10n.settings_speciesId_downloadConfirmBody(size),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            key: const ValueKey('species_id_download_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settings_speciesId_download(size)),
          ),
        ],
      ),
    );
    if (go ?? false) {
      await ref.read(speciesPackControllerProvider.notifier).download();
    }
  }

  Future<void> _confirmRemove(BuildContext context, int bytes) async {
    final l10n = context.l10n;
    // Read before the dialog: the page can go while it is up (the pane
    // rebuilt under it), and a removal the diver confirms still runs.
    final controller = ref.read(speciesPackControllerProvider.notifier);
    final offer = ref.read(
      speciesDownloadPromptDismissedNotifierProvider.notifier,
    );
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settings_speciesId_removeConfirmTitle),
        content: Text(
          l10n.settings_speciesId_removeConfirmBody(formatBytes(bytes)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            key: const ValueKey('species_id_remove_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settings_speciesId_remove),
          ),
        ],
      ),
    );
    if (go ?? false) {
      await controller.remove();
      // Removed on purpose: the app stops offering it (issue #4773). Written
      // after the removal, so a failed preference write cannot hold it up.
      await offer.setEnabled(true);
    }
  }

  Future<void> _confirmClear(BuildContext context) async {
    final l10n = context.l10n;
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settings_speciesId_clearConfirmTitle),
        content: Text(l10n.settings_speciesId_clearConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            key: const ValueKey('species_id_clear_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.settings_speciesId_clear),
          ),
        ],
      ),
    );
    if (!(go ?? false) || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = l10n.common_error_tryAgain;
    final cleanup = ref.read(identificationCleanupProvider);
    final service = ref.read(mediaIdentificationServiceProvider);
    try {
      // A scan still running would write back what is cleared.
      await service.settleAll();
      await cleanup.clearAll();
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<void> _showCredits(BuildContext context) {
    final l10n = context.l10n;
    final credits = ref.read(speciesPackControllerProvider.notifier).credits;
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settings_speciesId_credits),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final credit in credits)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      buildSettingsSectionHeader(context, credit.name),
                      if (credit.licence.isNotEmpty) Text(credit.licence),
                      if (credit.text.isNotEmpty) Text(credit.text),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.common_action_close),
          ),
        ],
      ),
    );
  }
}
