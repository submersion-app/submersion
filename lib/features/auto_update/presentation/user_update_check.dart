import 'dart:async';

import 'package:flutter/material.dart';

import 'package:clock/clock.dart';

import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// When each messenger last took the notice, while it has not closed, so
/// repeated clicks during one download add no copies of it.
final _noticeShownAt = Expando<DateTime>('autoUpdate_userCheckHeld');

/// How long a notice that has not closed still counts as showing.
/// `clearSnackBars` drops a queued snack bar without closing it, so the mark
/// cannot wait for the close alone.
const _noticeWindow = Duration(seconds: 10);

/// Runs a user's check for updates: the update banner's Install, the
/// Settings button and the macOS Check for Updates menu item.
///
/// While Sparkle downloads an update silently in the background it can show
/// nothing, and the plugin holds the check until the download ends. The click
/// would then look ignored, so this says the update is still downloading
/// (#5472). [messenger] is read only once the check returns, since the caller
/// may be gone by then.
Future<void> runUserUpdateCheck(
  UpdateStatusNotifier notifier, {
  required ScaffoldMessengerState? Function() messenger,
}) async {
  final held = await notifier.checkForUpdateInteractively();
  if (!held) return;
  final target = messenger();
  if (target == null || !target.mounted) return;
  final now = clock.now();
  final shownAt = _noticeShownAt[target];
  if (shownAt != null && now.difference(shownAt) < _noticeWindow) return;
  _noticeShownAt[target] = now;
  final notice = target.showSnackBar(
    SnackBar(
      content: Text(
        AppLocalizations.of(target.context).autoUpdate_userCheckHeld,
      ),
    ),
  );
  unawaited(
    notice.closed.whenComplete(() {
      if (identical(_noticeShownAt[target], now)) _noticeShownAt[target] = null;
    }),
  );
}
