import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:http/http.dart' as http;

import 'package:submersion/core/services/cloud_storage/http_timeouts.dart';
import 'package:submersion/core/services/logger_service.dart';

/// The attempts one storage request makes: logs each that fails, and says
/// whether another is worth making.
///
/// Attempts are cheap when they fail quickly, and the full number of them
/// rides out a handover or a brief loss of signal (#942). Against a server
/// that never answers, each one costs a whole timeout, so counting attempts
/// alone kept a sync retrying for minutes, with only its last error in the
/// log (issue #6290). Time spent waiting for a server that has shown no sign
/// of life is therefore limited too, to [silenceLimit].
class RequestAttempts {
  RequestAttempts({
    required LoggerService log,
    required this.request,
    required this.maxAttempts,
  }) : _log = log;

  /// How long a request waits, over all its attempts, without a sign of life
  /// from the server. Three connect timeouts, or two response timeouts.
  static const Duration silenceLimit = Duration(seconds: 45);

  /// The most one attempt adds to the silence. Under [silenceLimit], so a
  /// single hung attempt (a connection left over from another network, an app
  /// that was suspended) is always followed by a second one.
  static const Duration _attemptSilenceCap =
      TimeoutHttpClient.defaultResponseTimeout;

  final LoggerService _log;

  /// The request as the log names it. Must carry no credentials.
  final String request;
  final int maxAttempts;

  int _attempt = 0;
  Duration _silence = Duration.zero;
  bool _transferring = false;
  Stopwatch _watch = clock.stopwatch();

  /// Starts the next attempt. Call what it returns once this attempt is
  /// moving data: the server is there, so the time it takes is not silence.
  ///
  /// The callback belongs to its own attempt. An upload that timed out can
  /// still be sending in the background, which says nothing about the
  /// attempts after it.
  void Function() begin() {
    final attempt = ++_attempt;
    _transferring = false;
    _watch = clock.stopwatch()..start();
    return () {
      if (attempt == _attempt) _transferring = true;
    };
  }

  /// How long the current attempt has taken. Never negative: the stopwatch
  /// follows the wall clock, which can be set back.
  Duration get _elapsed {
    final elapsed = _watch.elapsed;
    return elapsed.isNegative ? Duration.zero : elapsed;
  }

  /// Logs that the current attempt ended in [error] without a reply. True
  /// when another attempt should follow.
  bool failed(Object error) {
    final elapsed = _elapsed;
    if (_transferring) {
      _silence = Duration.zero;
    } else {
      _silence += elapsed < _attemptSilenceCap ? elapsed : _attemptSilenceCap;
    }
    _report('$error', elapsed);
    return _attempt < maxAttempts && _silence < silenceLimit;
  }

  /// Logs that the server answered the current attempt with [status], one
  /// that may pass. True when another attempt should follow.
  bool refused(int status) {
    _silence = Duration.zero;
    _report('HTTP $status', _elapsed);
    return _attempt < maxAttempts;
  }

  void _report(String outcome, Duration elapsed) => _log.warning(
    '$request: attempt $_attempt of $maxAttempts failed after '
    '${(elapsed.inMilliseconds / 1000).toStringAsFixed(1)} s: $outcome',
  );
}

/// Whether sending [bodyBytes] is a transfer that can be under way, rather
/// than a small request that is written in one go and then waits.
bool isUploadBody(int? bodyBytes) =>
    bodyBytes != null && bodyBytes > TimeoutHttpClient.uploadBodyThresholdBytes;

/// A request that calls [onSending] when the transport starts to take its
/// body, which `dart:io` does only once the connection is open.
class ObservedUpload extends http.Request {
  ObservedUpload(
    super.method,
    super.url, {
    required Uint8List body,
    required this.onSending,
  }) {
    bodyBytes = body;
  }

  final void Function() onSending;

  @override
  http.ByteStream finalize() => http.ByteStream(
    super.finalize().map((chunk) {
      onSending();
      return chunk;
    }),
  );
}
