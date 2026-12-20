import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/app/app_exit_guard.dart';
import 'package:submersion/core/providers/provider.dart';

/// Opens the record at [location] straight in edit mode, as a hold on its
/// list row asks (issue #5732).
///
/// Unsaved changes elsewhere are asked about first, as a tap that opens a
/// record asks (issue #4527); declining leaves everything as it was. The
/// route is pushed, not gone to, so back returns to the list.
///
/// [onLeave] runs once the list is really being left, just before the push,
/// such as marking the row as the one opened: a diver who chose to keep
/// editing elsewhere opened nothing. [onRefused] runs instead when that
/// diver declines, as a tap's refused open reports it.
Future<void> openForEdit(
  BuildContext context,
  WidgetRef ref,
  String location, {
  VoidCallback? onLeave,
  VoidCallback? onRefused,
}) async {
  final left = await ref.read(appExitGuardProvider).mayLeave();
  if (!context.mounted) return;
  if (!left) {
    onRefused?.call();
    return;
  }
  onLeave?.call();
  unawaited(context.push('$location?mode=edit'));
}
