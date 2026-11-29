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
    final deadline = timeout == null ? null : DateTime.now().add(timeout);
    var current = uri;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      // A share whose server cannot be reached fails its session lookup;
      // that is a transport failure here, not a reason to throw.
      final Map<String, String>? auth;
      try {
        auth = await _credentials.headersFor(current);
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

  /// A GET whose body is read only up to [maxBytes] ([_TooLarge] past it)
  /// and only until [deadline] ([TimeoutException] then). Either way the
  /// subscription is cancelled, which drops the transfer.
  Future<http.Response> _getCapped(
    Uri url,
    Map<String, String> headers,
    int? maxBytes,
    DateTime? deadline,
  ) async {
    Duration left() {
      final rest = deadline!.difference(DateTime.now());
      return rest.isNegative ? Duration.zero : rest;
    }

    final request = http.Request('GET', url)..headers.addAll(headers);
    final sending = _client.send(request);
    final streamed = deadline == null
        ? await sending
        : await sending.timeout(left());
    final declared = streamed.contentLength;
    final ok = streamed.statusCode >= 200 && streamed.statusCode < 300;
    if (ok && maxBytes != null && declared != null && declared > maxBytes) {
      // Not read at all: cancelling the subscription drops the transfer.
      await streamed.stream.listen(null).cancel();
      throw const _TooLarge();
    }
    final body = BytesBuilder(copy: false);
    final done = Completer<void>();
    late final StreamSubscription<List<int>> reading;
    Timer? clock;
    void stop(Object error) {
      clock?.cancel();
      unawaited(reading.cancel());
      if (!done.isCompleted) done.completeError(error);
    }

    reading = streamed.stream.listen(
      (chunk) {
        body.add(chunk);
        if (ok && maxBytes != null && body.length > maxBytes) {
          stop(const _TooLarge());
        }
      },
      onError: (Object error, StackTrace stack) {
        clock?.cancel();
        if (!done.isCompleted) done.completeError(error, stack);
      },
      onDone: () {
        clock?.cancel();
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    if (deadline != null) {
      clock = Timer(left(), () => stop(TimeoutException('download', null)));
    }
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
