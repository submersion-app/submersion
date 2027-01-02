import 'dart:async';

import 'package:flutter/material.dart';

/// Opens a progress dialog on the root navigator that nothing but the run
/// closes, and returns its value: a share done, or null while unknown. The
/// caller pops the dialog and disposes the value.
ValueNotifier<double?> showInboxProgress(BuildContext context) {
  final progress = ValueNotifier<double?>(null);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (_, value, _) => LinearProgressIndicator(value: value),
          ),
        ),
      ),
    ),
  );
  return progress;
}
