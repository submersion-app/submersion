import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/web/remember_credentials_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Turns Remember sign-in on this device on or off, saying so when the
/// browser refuses to store the sign-in details: the switch then stays off.
Future<void> setRememberSignIn(
  BuildContext context,
  WidgetRef ref,
  bool value,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final message = context.l10n.web_rememberOnThisDevice_failed;
  try {
    await ref.read(rememberCredentialsProvider.notifier).set(value);
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }
}
