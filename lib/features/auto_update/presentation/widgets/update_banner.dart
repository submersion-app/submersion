import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/features/auto_update/presentation/update_status_text.dart';
import 'package:submersion/features/auto_update/presentation/user_update_check.dart';
import 'package:submersion/features/auto_update/presentation/widgets/update_banner_actions.dart';
import 'package:submersion/l10n/l10n_extension.dart';

class UpdateBanner extends ConsumerStatefulWidget {
  const UpdateBanner({super.key});

  @override
  ConsumerState<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends ConsumerState<UpdateBanner> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final status = ref.watch(updateStatusProvider);
    if (status is! UpdateAvailable && status is! ReadyToInstall) {
      return const SizedBox.shrink();
    }

    final downloadUrl = switch (status) {
      UpdateAvailable(:final downloadUrl) => downloadUrl,
      _ => null,
    };

    final theme = Theme.of(context);

    return MaterialBanner(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: Icon(Icons.system_update, color: theme.colorScheme.primary),
      content: Text(
        updateStatusText(status, context.l10n),
        style: theme.textTheme.bodyMedium,
      ),
      actions: [
        UpdateBannerActions(
          upgradeCommand: ref.watch(linuxUpgradeCommandProvider),
          downloadUrl: downloadUrl,
          onDownload: _openDownload,
          // Sparkle and WinSparkle install the update themselves: Install
          // opens their window, which offers it, or says the update is still
          // downloading when Sparkle cannot show it yet (#5472).
          onInstall: () => runUserUpdateCheck(
            ref.read(updateStatusProvider.notifier),
            messenger: () =>
                mounted ? ScaffoldMessenger.maybeOf(context) : null,
          ),
          onDismiss: () => setState(() => _dismissed = true),
        ),
      ],
    );
  }

  Future<void> _openDownload(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
