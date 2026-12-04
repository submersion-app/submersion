import 'package:flutter/material.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A favourite button that saves at once (the buddy star, the dive heart,
/// issue #5298). It shows each tap's value until the stored value catches
/// up, so a second quick tap goes from what the first one showed and undoes
/// it, rather than sending the same stale value again. A write that fails
/// is logged and the diver is told; the button then shows the stored value.
mixin FavoriteTap<T extends StatefulWidget> on State<T> {
  /// The value the latest tap set, shown until the stored one catches up.
  bool? _pending;

  /// Taps so far, so only the latest settles [_pending].
  int _taps = 0;

  /// The latest tap's write has landed: the next stored value ends
  /// [_pending].
  bool _landed = false;

  /// What the button shows: the latest tap's value, else [stored].
  bool shownFavorite(bool stored) => _pending ?? stored;

  /// The stored favourite as the widget has it now.
  bool get storedFavorite;

  /// Call from [didUpdateWidget]: a stored value that changes once the
  /// latest write has landed is the store's word, whatever it says.
  void followStoredFavorite(bool previous) {
    if (_landed && previous != storedFavorite) _settle();
  }

  /// Flips the shown favourite and saves it with [save]; [owner] names the
  /// log entry when the write fails.
  Future<void> tapFavorite(
    Future<void> Function(bool favorite) save,
    Type owner,
  ) async {
    final next = !shownFavorite(storedFavorite);
    final tap = ++_taps;
    setState(() {
      _pending = next;
      _landed = false;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = context.l10n.recordEdit_saveFailed;
    try {
      await save(next);
      if (!mounted || tap != _taps) return;
      _landed = true;
      if (storedFavorite == next) _settle();
    } catch (e, stackTrace) {
      LoggerService.forClass(
        owner,
      ).error('Failed to set favourite', error: e, stackTrace: stackTrace);
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
      if (mounted && tap == _taps) _settle();
    }
  }

  void _settle() => setState(() {
    _pending = null;
    _landed = false;
  });
}
