import 'dart:async';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/passport_link_dispatcher.dart';

/// What a voice assistant opens to show the last dive. The Swift and Kotlin
/// code hold the same text.
const String lastDiveLink = 'submersion://last-dive';

final _log = LoggerService.forClass(LastDiveLinkDispatcher);

/// Opens the last dive when [lastDiveLink] arrives: once for each request,
/// and not before the app can show a dive.
class LastDiveLinkDispatcher {
  LastDiveLinkDispatcher({
    required IncomingLinkSource source,
    required Future<void> Function() open,
    DateTime Function()? clock,
  }) : _source = source,
       _open = open,
       _clock = clock ?? DateTime.now;

  /// The same request can arrive twice, as other links do.
  static const _repeatWindow = Duration(seconds: 2);

  final IncomingLinkSource _source;
  final Future<void> Function() _open;
  final DateTime Function() _clock;

  StreamSubscription<String>? _subscription;
  bool _ready = false;
  bool _pending = false;
  DateTime? _lastAt;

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

  /// Ready once a dive can be shown; a request from before then opens now.
  void setReady(bool ready) {
    _ready = ready;
    if (!ready || !_pending) return;
    _pending = false;
    _openContained();
  }

  void _onLink(String text) {
    if (!_isLastDiveLink(text)) return;
    final now = _clock();
    final sinceLast = _lastAt == null ? null : now.difference(_lastAt!);
    // Negative once the phone's clock was set back: a new request, not a
    // repeat.
    if (sinceLast != null &&
        !sinceLast.isNegative &&
        sinceLast < _repeatWindow) {
      return;
    }
    _lastAt = now;
    if (_ready) {
      _openContained();
    } else {
      _pending = true;
    }
  }

  void _openContained() {
    unawaited(
      _open().catchError((Object e, StackTrace stackTrace) {
        _log.error(
          'Failed to open the last dive',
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

/// A scheme and host are case-insensitive, and a system may add the slash.
bool _isLastDiveLink(String text) {
  final link = text.toLowerCase();
  return link == lastDiveLink || link == '$lastDiveLink/';
}
