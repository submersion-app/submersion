import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Runs a user's check for updates: the update banner's Install, the
/// Settings button and the macOS Check for Updates menu item.
///
/// While Sparkle downloads an update silently in the background it can show
/// nothing, and the plugin holds the check until the download ends. The click
/// would then look ignored, so this says the update is still downloading
/// (#5472). [messenger] is read only once the check returns, since the caller
/// may be gone by then.
/// The messengers showing or queueing the notice, so repeated clicks during
/// one download add no copies of it.
final _showingNotice = Expando<bool>('autoUpdate_userCheckHeld');

Future<void> runUserUpdateCheck(
  UpdateStatusNotifier notifier, {
  required ScaffoldMessengerState? Function() messenger,
}) async {
  final held = await notifier.checkForUpdateInteractively();
  if (!held) return;
  final target = messenger();
  if (target == null || !target.mounted) return;
  if (_showingNotice[target] == true) return;
  _showingNotice[target] = true;
  final notice = target.showSnackBar(
    SnackBar(
      content: Text(
        AppLocalizations.of(target.context).autoUpdate_userCheckHeld,
      ),
    ),
  );
  unawaited(notice.closed.whenComplete(() => _showingNotice[target] = null));
}
