import 'dart:async';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/passport_link_dispatcher.dart';

/// Where a tap on the iOS widget or Live Activity leads. `SurfacePayload.swift`
/// holds the same address.
const kNoFlyLink = 'submersion://no-fly';

/// Opens the no-fly page for [kNoFlyLink], and none before the app can show
/// it.
class NoFlyLinkDispatcher {
  NoFlyLinkDispatcher({
    required IncomingLinkSource source,
    required void Function() open,
  }) : _source = source,
       _open = open;

  static final _log = LoggerService.forClass(NoFlyLinkDispatcher);

  final IncomingLinkSource _source;
  final void Function() _open;

  StreamSubscription<String>? _subscription;
  bool _ready = false;
  bool _pending = false;

  void start() {
    _subscription ??= _source.links.listen(
      _onLink,
      onError: (Object e, StackTrace stackTrace) => _log.warning(
        'An incoming link could not be read',
        error: e,
        stackTrace: stackTrace,
      ),
    );
  }

  /// Ready once the page can open; a link that arrived before then opens now.
  void setReady(bool ready) {
    _ready = ready;
    if (!ready || !_pending) return;
    _pending = false;
    _open();
  }

  void _onLink(String text) {
    if (text != kNoFlyLink) return;
    if (_ready) {
      _open();
    } else {
      _pending = true;
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
