import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Takes a signature just drawn: its strokes, and the size of the canvas
/// they were drawn on. The strokes are in canvas-local coordinates, so
/// rendering them at any other size crops the signature.
///
/// The sheet stays open until the future completes, and keeps the drawing
/// when it fails.
typedef SignatureDrawn =
    FutureOr<void> Function(List<List<Offset>> strokes, Size canvasSize);

/// Hands a signature sheet's drawing over and closes the sheet once it is
/// held (issue #6303).
///
/// The drawing becomes an image off the main thread. A sheet closed before
/// that gave back a page whose Save ended a sitting with nothing in it yet,
/// and the finished signature was dropped.
mixin SignatureSheetSaving<T extends StatefulWidget> on State<T> {
  static final _log = LoggerService.forClass(SignatureSheetSaving);

  bool _saving = false;
  bool _saveFailed = false;

  /// Whether a drawing is being handed over: the pad and its buttons take
  /// no input meanwhile.
  bool get isSaving => _saving;

  /// Runs [save] and closes the sheet; when it fails, the sheet stays, with
  /// the drawing on it and [saveHint] saying so.
  Future<void> saveThenClose(FutureOr<void> Function() save) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await save();
    } catch (error, stackTrace) {
      _log.error(
        'Failed to hold a drawn signature',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
      return;
    }
    // It still counts as saving: the sheet takes no input as it closes.
    if (mounted) Navigator.of(context).pop();
  }

  /// Keeps the sheet up while [isSaving]: no back gesture, Escape or tap
  /// beside it closes it.
  Widget holdOpenWhileSaving(Widget child) =>
      PopScope(canPop: !_saving, child: child);

  /// The line below the pad: [hint], or that the last try failed.
  Widget saveHint(BuildContext context, String hint) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: _saveFailed,
      child: Text(
        _saveFailed ? context.l10n.common_error_tryAgain : hint,
        style: theme.textTheme.bodySmall?.copyWith(
          color: _saveFailed
              ? theme.colorScheme.error
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
