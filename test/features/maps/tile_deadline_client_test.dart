import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:submersion/features/maps/data/services/tile_deadline_client.dart';

/// A transport that behaves as `IOClient` does with an abortable request:
/// completing the trigger fails a pending send, or ends a streaming body,
/// with [http.RequestAbortedException].
class _FakeTransport extends http.BaseClient {
  _FakeTransport({this.headersArrive = true, this.body});

  final bool headersArrive;

  /// Body chunks; null delivers none and never closes, like a stalled socket.
  final List<List<int>>? body;

  final List<http.BaseRequest> sent = [];
  bool aborted = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    sent.add(request);
    final trigger = (request as http.Abortable).abortTrigger;
    final headers = Completer<http.StreamedResponse>();
    final bodyOut = StreamController<List<int>>();
    trigger?.whenComplete(() {
      aborted = true;
      final error = http.RequestAbortedException(request.url);
      if (!headers.isCompleted) {
        headers.completeError(error);
      } else if (!bodyOut.isClosed) {
        bodyOut
          ..addError(error)
          ..close();
      }
    });
    if (headersArrive) {
      final chunks = body;
      if (chunks != null) {
        chunks.forEach(bodyOut.add);
        unawaited(bodyOut.close());
      }
      headers.complete(http.StreamedResponse(bodyOut.stream, 200));
    }
    return headers.future;
  }
}

const _response = Duration(milliseconds: 60);
const _idle = Duration(milliseconds: 60);
final _url = Uri.parse('https://tile.example/4/5/6.png');

TileDeadlineClient _client(http.Client inner) => TileDeadlineClient(
  inner,
  responseTimeout: _response,
  idleTimeout: _idle,
  connectTimeout: const Duration(seconds: 15),
);

void main() {
  test('a response past its deadline aborts the request', () async {
    // Only stopping the wait would leave the socket open while the map
    // retries, so a stalled connection would pile up requests (issue #5442).
    final transport = _FakeTransport(headersArrive: false);

    await expectLater(
      _client(transport).get(_url),
      throwsA(isA<TimeoutException>()),
    );
    // The transport hears the trigger on a later microtask, as IOClient does.
    await Future<void>.delayed(Duration.zero);
    expect(transport.aborted, isTrue);
  });

  test('a body that goes quiet aborts the request', () async {
    final transport = _FakeTransport();
    final response = await _client(transport).send(http.Request('GET', _url));

    await expectLater(
      response.stream.toBytes(),
      throwsA(isA<TimeoutException>()),
    );
    expect(transport.aborted, isTrue);
  });

  test('a tile that loads in time is untouched and not aborted', () async {
    final transport = _FakeTransport(
      body: [
        [1, 2],
        [3],
      ],
    );
    final request = http.Request('GET', _url)
      ..headers['User-Agent'] = 'Submersion'
      ..followRedirects = false
      ..maxRedirects = 2
      ..persistentConnection = false;

    final response = await _client(transport).send(request);

    expect(await response.stream.toBytes(), [1, 2, 3]);
    final sent = transport.sent.single;
    expect(sent.url, _url);
    expect(sent.method, 'GET');
    expect(sent.headers['User-Agent'], 'Submersion');
    expect(sent.followRedirects, isFalse);
    expect(sent.maxRedirects, 2);
    expect(sent.persistentConnection, isFalse);
    // Past both deadlines, a finished load must not be aborted after the
    // fact.
    await Future<void>.delayed(_response * 2);
    expect(transport.aborted, isFalse);
  });

  test("the caller's own abort still reaches the transport", () async {
    final transport = _FakeTransport(headersArrive: false);
    final abort = Completer<void>();
    final pending = _client(
      transport,
    ).send(http.AbortableRequest('GET', _url, abortTrigger: abort.future));

    abort.complete();

    // An abort the caller asked for is not a deadline: RetryClient rethrows
    // it rather than retrying.
    await expectLater(pending, throwsA(isA<http.RequestAbortedException>()));
    expect(transport.aborted, isTrue);
  });
}
