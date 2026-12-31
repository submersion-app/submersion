import 'dart:math';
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
/// log (issue #6290). The silence each attempt ends in, meaning the time since
/// it last showed a sign of life, is therefore limited too: over all attempts
/// together, to [silenceLimit]. Only a reply clears it. A server that takes
/// every upload whole and never answers one is as good as gone.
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
  Duration _lastSign = Duration.zero;
  bool _answered = false;
  Stopwatch _watch = clock.stopwatch();

  /// Starts the next attempt. Tell what it returns about each sign of life.
  RequestAttempt begin() {
    _attempt++;
    _lastSign = Duration.zero;
    _answered = false;
    _watch = clock.stopwatch()..start();
    return RequestAttempt._(this, _attempt);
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
    if (_answered) {
      _silence = Duration.zero;
    } else if (elapsed > _lastSign) {
      final silent = elapsed - _lastSign;
      _silence += silent < _attemptSilenceCap ? silent : _attemptSilenceCap;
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

/// One attempt, as [RequestAttempts.begin] starts it.
///
/// Its signs of life count for this attempt only. An upload that timed out can
/// still be sending in the background, which says nothing about the attempts
/// after it.
class RequestAttempt {
  RequestAttempt._(this._attempts, this._number);

  final RequestAttempts _attempts;
  final int _number;

  bool get _isCurrent => _number == _attempts._attempt;

  /// The upload moved on: the transport took more of the body.
  void progressed() {
    if (_isCurrent) _attempts._lastSign = _attempts._elapsed;
  }

  /// The server's reply started to arrive.
  void answered() {
    if (_isCurrent) _attempts._answered = true;
  }
}

/// Whether sending [bodyBytes] is a transfer that can be under way, rather
/// than a small request that is written in one go and then waits.
bool isUploadBody(int? bodyBytes) =>
    bodyBytes != null && bodyBytes > TimeoutHttpClient.uploadBodyThresholdBytes;

/// A request that hands over its body in pieces and calls [onProgress] as the
/// transport takes each one.
///
/// `dart:io` takes the first once the connection is open, and each one after
/// it once the socket has room, so a call means that the upload is moving. As
/// a single piece, which is how [http.Request] hands it over, a body of any
/// size would be taken at once. A browser does take every piece at once, and
/// says nothing about the upload after that.
class ObservedUpload extends http.Request {
  ObservedUpload(
    super.method,
    super.url, {
    required Uint8List body,
    required this.onProgress,
  }) {
    bodyBytes = body;
  }

  /// The size `File.openRead` reads in, so both kinds of upload move alike.
  static const int _pieceBytes = 64 * 1024;

  final void Function() onProgress;

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(Stream.fromIterable(_pieces(bodyBytes)));
  }

  /// Lazy: each piece is made when the transport asks for it.
  Iterable<List<int>> _pieces(Uint8List body) sync* {
    for (var start = 0; start < body.length; start += _pieceBytes) {
      onProgress();
      yield Uint8List.sublistView(
        body,
        start,
        min(start + _pieceBytes, body.length),
      );
    }
  }
}
