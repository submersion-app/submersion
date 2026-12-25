import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Tells the diver that a view-only browser refused a change (issue #4165),
/// so a control the screens failed to hide is not simply dead.
///
/// One tap can be refused for several tables, so a burst gets one message.
class ViewOnlyRefusalNotice {
  ViewOnlyRefusalNotice(
    this._messenger, {
    Stream<String>? refusals,
    DateTime Function() now = DateTime.now,
  }) : _now = now {
    _subscription = (refusals ?? ViewOnlyRefusals.instance.stream).listen(
      (_) => _show(),
    );
  }

  static const _quiet = Duration(seconds: 10);

  final GlobalKey<ScaffoldMessengerState> _messenger;
  final DateTime Function() _now;
  late final StreamSubscription<String> _subscription;
  DateTime? _shownAt;

  void _show() {
    final shownAt = _shownAt;
    final now = _now();
    if (shownAt != null && now.difference(shownAt) < _quiet) return;
    final context = _messenger.currentContext;
    if (context == null) return;
    _shownAt = now;
    _messenger.currentState?.showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).viewOnly_refused)),
    );
  }

  void dispose() => unawaited(_subscription.cancel());
}
