import 'dart:async';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_computer/presentation/services/dive_cable_attach_source.dart';

final _log = LoggerService.forClass(DiveCableAttachDispatcher);

/// Opens the dive computer import screen for each download cable plugged in
/// (issue #5689), and none before the app can show a page: a cable that
/// launched the app arrives ahead of the navigator, and on a fresh install
/// ahead of the end of setup.
class DiveCableAttachDispatcher {
  DiveCableAttachDispatcher({
    required DiveCableAttachSource source,
    required Future<void> Function(AttachedDiveCable cable) open,
  }) : _source = source,
       _open = open;

  final DiveCableAttachSource _source;
  final Future<void> Function(AttachedDiveCable cable) _open;

  StreamSubscription<AttachedDiveCable>? _subscription;
  bool _ready = false;
  AttachedDiveCable? _pending;

  /// Attaches already taken: the handler can push a cable and also hand it
  /// over as the pending one when it arrives during that read.
  final _seenAttachIds = <int>{};

  void start() {
    _subscription ??= _source.attached.listen(
      _onAttached,
      onError: (Object e, StackTrace stackTrace) => _log.warning(
        'A plugged-in cable could not be read',
        error: e,
        stackTrace: stackTrace,
      ),
    );
  }

  /// Ready once the app can open a page; a cable that arrived before then
  /// opens now. Only the latest one waits: they all lead to the same screen.
  void setReady(bool ready) {
    _ready = ready;
    final pending = _pending;
    if (!ready || pending == null) return;
    _pending = null;
    _openContained(pending);
  }

  void _onAttached(AttachedDiveCable cable) {
    final attachId = cable.attachId;
    if (attachId != null && !_seenAttachIds.add(attachId)) return;
    if (_ready) {
      _openContained(cable);
    } else {
      _pending = cable;
    }
  }

  void _openContained(AttachedDiveCable cable) {
    // Released when its screen is tried, not when it succeeds: a cable whose
    // screen cannot open must not come back after every restart.
    _source.opened(cable);
    unawaited(
      _open(cable).catchError((Object e, StackTrace stackTrace) {
        _log.error(
          'Failed to open the import screen for $cable',
          error: e,
          stackTrace: stackTrace,
        );
      }),
    );
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
