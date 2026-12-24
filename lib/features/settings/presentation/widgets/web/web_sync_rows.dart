import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/web/remember_credentials_provider.dart';
import 'package:submersion/core/platform/web_database_status.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/web/google_client_id_change.dart';
import 'package:submersion/features/settings/presentation/widgets/web/remember_switch_action.dart';
import 'package:submersion/features/settings/presentation/widgets/web/web_forget_device_action.dart';
import 'package:submersion/features/settings/presentation/widgets/web/web_storage_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The rows a browser adds to the Sync page (issue #4121): which storage
/// the database landed in, the remember switch, the Google client id entered
/// on a self-hosted site (issue #4167), and Forget this device.
class WebSyncRows extends ConsumerWidget {
  const WebSyncRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final status = ref.watch(webDatabaseStatusProvider);
    final persists = status?.persists ?? true;
    // Forgetting wipes every database the site keeps, the real library
    // behind the sample among them, so demo mode leaves it unavailable as
    // Settings > Data does (#4187).
    final demoActive = ref.watch(demoModeActiveProvider);
    // A site with a built-in id never uses an entered one.
    final googleClientId = ref.watch(googleBuiltInWebClientIdProvider) == null
        ? ref.watch(storedGoogleWebClientIdProvider).value
        : null;
    return Column(
      children: [
        ListTile(
          leading: Icon(
            persists ? Icons.storage : Icons.warning_amber,
            color: persists ? null : Theme.of(context).colorScheme.error,
          ),
          title: Text(l10n.web_storage_title),
          subtitle: status == null
              ? null
              : Text(describeWebStorage(l10n, status)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.key),
          title: Text(l10n.web_rememberOnThisDevice_title),
          subtitle: Text(rememberSwitchSubtitle(l10n, status)),
          value: ref.watch(rememberCredentialsProvider),
          onChanged: (value) => setRememberSignIn(context, ref, value),
        ),
        if (googleClientId != null)
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(l10n.web_googleClientId_title),
            subtitle: Text(googleClientId),
            trailing: const Icon(Icons.edit),
            onTap: () => changeGoogleClientId(context),
          ),
        ListTile(
          enabled: !demoActive,
          leading: Icon(
            Icons.delete_forever,
            color: demoActive ? null : Theme.of(context).colorScheme.error,
          ),
          title: Text(l10n.web_forgetDevice_title),
          subtitle: Text(
            demoActive
                ? l10n.demo_row_unavailable
                : l10n.web_forgetDevice_subtitle,
          ),
          onTap: () => confirmAndForgetDevice(context, ref),
        ),
      ],
    );
  }
}
