import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/web/remember_credentials_provider.dart';
import 'package:submersion/core/platform/web_database_status.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/settings/presentation/widgets/google_web_client_id_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Changes the client id a self-hosted site signs in to Google with (issue
/// #4167): the dialog filled in with the stored one, then the reload a new
/// one needs.
Future<void> changeGoogleClientId(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final current = await container.read(googleWebClientIdStoreProvider).read();
  if (!context.mounted) return;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => GoogleWebClientIdDialog(currentId: current),
  );
  if (saved != true || !context.mounted) return;
  await googleClientIdReady(context);
}

/// Whether a Google sign-in on this page would use the stored client id.
///
/// Google's web sign-in takes one id for the life of the page, so once it has
/// started with another this asks to reload and answers false. The page is
/// only ever reloaded by the user's tap, since a reload can lose the other
/// sign-ins, the passphrase and, in a browser that stores nothing, the dives.
Future<bool> googleClientIdReady(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final started = container.read(googlePageClientIdProvider)();
  if (started == null) return true;
  final stored = await container.read(googleWebClientIdStoreProvider).read();
  if (stored == null || stored == started) return true;
  if (!context.mounted) return false;
  final reload = await showDialog<bool>(
    context: context,
    builder: (_) => const _ReloadQuestion(),
  );
  if (reload == true) container.read(googleClientIdReloadProvider)();
  return false;
}

/// Asks to reload, saying what this browser would lose.
class _ReloadQuestion extends ConsumerWidget {
  const _ReloadQuestion();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final losesDives = ref.watch(webDatabaseStatusProvider)?.persists == false;
    return AlertDialog(
      title: Text(l10n.web_googleClientId_reloadTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Spacing.s12,
          children: [
            Text(l10n.web_googleClientId_reloadBody),
            if (!ref.watch(rememberCredentialsProvider))
              Text(l10n.web_googleClientId_reloadForgets),
            if (losesDives) Text(l10n.web_googleClientId_reloadLosesDives),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.web_googleClientId_reloadLater),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.settings_cloudSync_reloadPage),
        ),
      ],
    );
  }
}
