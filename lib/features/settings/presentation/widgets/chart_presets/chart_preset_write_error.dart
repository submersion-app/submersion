import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// Tells the diver that a write to a chart preset did not land, and why
/// (issue #5504).
///
/// Made before the write is awaited, because the page that asked for it
/// can be gone by the time it fails: [show] needs no context.
class ChartPresetWriteError {
  ChartPresetWriteError.of(BuildContext context)
    : _messenger = ScaffoldMessenger.of(context),
      _label = context.l10n.common_label_error,
      _color = Theme.of(context).colorScheme.error;

  final ScaffoldMessengerState _messenger;
  final String _label;
  final Color _color;

  void show(Object error) {
    _messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('$_label: $error'), backgroundColor: _color),
      );
  }
}
