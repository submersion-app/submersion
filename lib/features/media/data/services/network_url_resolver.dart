import 'dart:async';
import 'dart:io' show HttpDate, HttpException;
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:submersion/features/media/data/services/network_credentials_service.dart';

sealed class NetworkBytesResult {
  const NetworkBytesResult();
}

class NetworkBytesOk extends NetworkBytesResult {
  const NetworkBytesOk({
    required this.bytes,
    required this.contentType,
    required this.finalUrl,
    this.lastModified,
  });
  final Uint8List bytes;
  final String? contentType;
  final String finalUrl;

  /// Parsed value of the response `Last-Modified` header, if present and
  /// well-formed. `HttpDate.parse` returns a UTC `DateTime`, so this
  /// already conforms to the codebase's wall-clock-UTC convention.
  final DateTime? lastModified;
}

class NetworkBytesUnauthenticated extends NetworkBytesResult {
  const NetworkBytesUnauthenticated();
}

class NetworkBytesError extends NetworkBytesResult {
  const NetworkBytesError(this.message, {this.statusCode});
  final String message;

  /// The HTTP status the host answered with, or null when there was no
  /// answer at all (a transport failure, or too many redirects).
  ///
  /// Carried so a caller can tell "the host says this is gone" from "the
  /// host would not tell me": only 404 and 410 are a positive finding of
  /// absence, and the orphan flag is sticky and syncs, so guessing from a
  /// 403 or a 503 marks a live library missing on every device.
  final int? statusCode;
}

class NetworkUrlResolver {
  NetworkUrlResolver({
    required http.Client client,
    required NetworkCredentialsService credentials,
    int maxRedirects = 5,
  }) : _client = client,
       _credentials = credentials,
       _maxRedirects = maxRedirects;

  final http.Client _client;
  final NetworkCredentialsService _credentials;
  final int _maxRedirects;

  /// [maxBytes] stops reading once the answer grows past it, or before it
  /// starts when the server says it is larger: a caller that wants only a
  /// photo is never made to hold a file of any size (issue #5127). Without
  /// it the whole answer is read, as before.
  ///
  /// [timeout] is the whole fetch's time, redirects included: when it runs
  /// out the transfer is cancelled, not only no longer waited for.
  Future<NetworkBytesResult> fetch(
    Uri uri, {
    Map<String, String>? extraHeaders,
    int? maxBytes,
    Duration? timeout,
  }) async {
    // Measured on a monotonic clock: a device clock set while it fetches
    // neither stretches the time nor ends it early.
    final deadline = timeout == null ? null : _Deadline(timeout);
    var current = uri;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      // A share whose server cannot be reached fails its session lookup;
      // that is a transport failure here, not a reason to throw.
      final Map<String, String>? auth;
      try {
        final lookup = _credentials.headersFor(current);
        auth = deadline == null
            ? await lookup
            : await lookup.timeout(deadline.left);
      } on TimeoutException {
        return const NetworkBytesError('timed out');
      } catch (e) {
        return NetworkBytesError('transport: $e');
      }
      final headers = <String, String>{...?extraHeaders, ...?auth};
      final http.Response response;
      try {
        response = maxBytes == null && deadline == null
            ? await _client.get(current, headers: headers)
            : await _getCapped(current, headers, maxBytes, deadline);
      } on _TooLarge {
        return const NetworkBytesError('larger than allowed');
      } on TimeoutException {
        return const NetworkBytesError('timed out');
      } catch (e) {
        return NetworkBytesError('transport: $e');
      }
      final code = response.statusCode;
      if (code == 401) return const NetworkBytesUnauthenticated();
      if (code >= 300 && code < 400) {
        final loc = response.headers['location'];
        if (loc == null) {
          return NetworkBytesError('$code without Location', statusCode: code);
        }
        current = current.resolve(loc);
        continue;
      }
      if (code >= 200 && code < 300) {
        return NetworkBytesOk(
          bytes: response.bodyBytes,
          contentType: response.headers['content-type'],
          finalUrl: current.toString(),
          lastModified: _parseLastModified(response.headers['last-modified']),
        );
      }
      return NetworkBytesError('HTTP $code', statusCode: code);
    }
    return const NetworkBytesError('Too many redirects');
  }

  /// A GET whose body is read only up to [maxBytes] ([_TooLarge] past it
  /// for a success, cut for any other status), and only until [deadline] ([TimeoutException]
  /// then). Past either the request is aborted, which drops the transfer,
  /// also while it still waits for the answer's headers.
  Future<http.Response> _getCapped(
    Uri url,
    Map<String, String> headers,
    int? maxBytes,
    _Deadline? deadline,
  ) async {
    final abort = Completer<void>();
    Object? reason;
    void abortWith(Object error) {
      reason ??= error;
      if (!abort.isCompleted) abort.complete();
    }

    final clock = deadline == null
        ? null
        : Timer(
            deadline.left,
            () => abortWith(TimeoutException('download', null)),
          );
    try {
      final request = http.AbortableRequest(
        'GET',
        url,
        abortTrigger: abort.future,
      )..headers.addAll(headers);
      final sending = _client.send(request);
      // Not waited for past the deadline even by a client that cannot
      // abort; an answer that still comes is then dropped unread.
      final first =
          await Future.any<http.StreamedResponse?>([
            sending,
            abort.future.then((_) => null),
          ]).catchError((Object error) {
            if (error is http.RequestAbortedException) return null;
            throw error;
          });
      if (first == null || reason != null) {
        unawaited(
          sending.then(
            (answer) => answer.stream.listen(null).cancel(),
            onError: (Object _) {},
          ),
        );
        throw reason ?? TimeoutException('download', null);
      }
      final streamed = first;
      final declared = streamed.contentLength;
      final ok = streamed.statusCode >= 200 && streamed.statusCode < 300;
      if (ok && maxBytes != null && declared != null && declared > maxBytes) {
        // Not read at all: aborting drops the transfer.
        abortWith(const _TooLarge());
        await streamed.stream.listen(null).cancel();
        throw const _TooLarge();
      }
      return await _readCapped(
        streamed,
        maxBytes,
        ok: ok,
        aborted: abort.future,
        abortWith: abortWith,
        reason: () => reason,
      );
    } finally {
      clock?.cancel();
    }
  }

  /// Reads [streamed]'s body up to [maxBytes], ending with the error
  /// [abortWith] was given once [aborted] completes. Past [maxBytes] an
  /// answer that is not [ok] is cut, not refused: its status is what tells,
  /// so a refusal or a redirect still reads as one.
  Future<http.Response> _readCapped(
    http.StreamedResponse streamed,
    int? maxBytes, {
    required bool ok,
    required Future<void> aborted,
    required void Function(Object error) abortWith,
    required Object? Function() reason,
  }) async {
    final body = BytesBuilder(copy: false);
    final done = Completer<void>();
    late final StreamSubscription<List<int>> reading;
    void stop(Object error) {
      abortWith(error);
      unawaited(reading.cancel());
      if (!done.isCompleted) done.completeError(error);
    }

    reading = streamed.stream.listen(
      (chunk) {
        if (done.isCompleted) return;
        body.add(chunk);
        if (maxBytes != null && body.length > maxBytes) {
          if (ok) return stop(const _TooLarge());
          // Completed first, so the abort below ends nothing more.
          done.complete();
          abortWith(const _TooLarge());
          unawaited(reading.cancel());
        }
      },
      onError: (Object error, StackTrace stack) {
        if (done.isCompleted) return;
        final why = reason();
        if (error is http.RequestAbortedException && why != null) {
          done.completeError(why);
        } else {
          done.completeError(error, stack);
        }
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    unawaited(
      aborted.then((_) {
        if (!done.isCompleted) {
          stop(reason() ?? TimeoutException('download', null));
        }
      }),
    );
    await done.future;
    return http.Response.bytes(
      body.takeBytes(),
      streamed.statusCode,
      headers: streamed.headers,
      request: streamed.request,
    );
  }

  /// Parses an HTTP `Last-Modified` header into a UTC [DateTime].
  ///
  /// `HttpDate.parse` accepts the RFC 1123, RFC 850, and asctime formats
  /// per RFC 7231 section 7.1.1.1, and always returns a UTC value. Returns
  /// `null` for missing or malformed input rather than throwing — this is
  /// metadata that's allowed to be absent.
  DateTime? _parseLastModified(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return HttpDate.parse(raw);
    } on HttpException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// An answer grew past what the caller allows.
class _TooLarge implements Exception {
  const _TooLarge();
}

/// The end of a fetch's time, on a monotonic clock ([Stopwatch]).
class _Deadline {
  _Deadline(this._total) : _clock = Stopwatch()..start();

  final Duration _total;
  final Stopwatch _clock;

  /// The time still left, never negative.
  Duration get left {
    final rest = _total - _clock.elapsed;
    return rest.isNegative ? Duration.zero : rest;
  }
}
