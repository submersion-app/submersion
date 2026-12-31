import 'dart:async';

import 'package:http/http.dart' as http;

/// An [http.Client] decorator that gives every tile request deadlines and,
/// when one passes, aborts the request on its transport (issue #5442).
///
/// `Future.timeout` alone only stops waiting: the socket stays open with the
/// request still in flight, while the map's retrier starts another. On a
/// connection that has gone quiet those would pile up. Here each request is
/// sent as an [http.AbortableRequest] whose trigger fires on the first of the
/// caller's own abort, the [responseTimeout] for the headers, or an
/// [idleTimeout] gap in the body, so `IOClient` (and the browser client)
/// closes the request.
///
/// A deadline surfaces as a [TimeoutException], which `RetryClient` may retry
/// and the tile error handler logs as a weak network. An abort the caller
/// asked for stays an [http.RequestAbortedException].
class TileDeadlineClient extends http.BaseClient {
  TileDeadlineClient(
    this._inner, {
    required this.responseTimeout,
    required this.idleTimeout,
    required this.connectTimeout,
  });

  final http.Client _inner;

  /// How long a request may wait for the server's response headers.
  final Duration responseTimeout;

  /// Longest gap the response body may go without delivering a byte.
  final Duration idleTimeout;

  /// The TCP connect deadline configured on [_inner]'s socket layer; kept
  /// here so the configuration can be asserted.
  final Duration connectTimeout;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final abort = Completer<void>();
    void fireAbort() {
      if (!abort.isCompleted) abort.complete();
    }

    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(abortTrigger.whenComplete(fireAbort).catchError((_) {}));
    }

    final response = await _inner
        .send(_abortableCopy(request, abort.future))
        .timeout(
          responseTimeout,
          onTimeout: () {
            fireAbort();
            throw TimeoutException(
              'No response headers for ${request.url}',
              responseTimeout,
            );
          },
        );

    return http.StreamedResponse(
      _watchIdle(response.stream, fireAbort, request.url),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();

  /// [request] re-sent with [trigger], body and settings intact.
  static http.BaseRequest _abortableCopy(
    http.BaseRequest request,
    Future<void> trigger,
  ) {
    final copy =
        http.AbortableStreamedRequest(
            request.method,
            request.url,
            abortTrigger: trigger,
          )
          ..contentLength = request.contentLength
          ..followRedirects = request.followRedirects
          ..maxRedirects = request.maxRedirects
          ..persistentConnection = request.persistentConnection
          ..headers.addAll(request.headers);
    request.finalize().listen(
      copy.sink.add,
      onError: copy.sink.addError,
      onDone: copy.sink.close,
      cancelOnError: true,
    );
    return copy;
  }

  /// [body], failed with a [TimeoutException] and its request aborted once
  /// it goes [idleTimeout] without a byte.
  Stream<List<int>> _watchIdle(
    Stream<List<int>> body,
    void Function() abort,
    Uri url,
  ) {
    late final StreamController<List<int>> out;
    StreamSubscription<List<int>>? source;
    Timer? idle;

    void arm() {
      idle?.cancel();
      idle = Timer(idleTimeout, () {
        abort();
        out.addError(
          TimeoutException('Tile body stalled for $url', idleTimeout),
        );
        unawaited(out.close());
        unawaited(source?.cancel());
      });
    }

    out = StreamController<List<int>>(
      onListen: () {
        arm();
        source = body.listen(
          (chunk) {
            arm();
            out.add(chunk);
          },
          onError: (Object error, StackTrace stack) {
            if (!out.isClosed) out.addError(error, stack);
          },
          onDone: () {
            idle?.cancel();
            if (!out.isClosed) unawaited(out.close());
          },
        );
      },
      onPause: () {
        idle?.cancel();
        source?.pause();
      },
      onResume: () {
        arm();
        source?.resume();
      },
      onCancel: () {
        idle?.cancel();
        return source?.cancel();
      },
    );
    return out.stream;
  }
}
