import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/features/media/data/services/video_size_probe.dart';

/// Asking a server how long a video is, with one byte of it (issue #6158).
void main() {
  final url = Uri.parse('https://immich.example.com/api/assets/a/original');

  Future<SizeProbe> probe(
    http.StreamedResponse Function() answer, {
    void Function(http.BaseRequest)? onRequest,
  }) => probeVideoSize(
    MockClient.streaming((request, _) async {
      onRequest?.call(request);
      return answer();
    }),
    url,
    headers: const {'x-api-key': 'key'},
  );

  http.StreamedResponse reply(
    int status, {
    Map<String, String> headers = const {},
    int? length,
    Stream<List<int>>? body,
  }) => http.StreamedResponse(
    body ?? Stream.value([0]),
    status,
    headers: headers,
    contentLength: length,
  );

  test('asks for one byte, with the source\'s headers', () async {
    late http.BaseRequest asked;
    await probe(
      () => reply(206, headers: {'content-range': 'bytes 0-0/5'}),
      onRequest: (r) => asked = r,
    );
    expect(asked.method, 'GET');
    expect(asked.url, url);
    expect(asked.headers['Range'], 'bytes=0-0');
    expect(asked.headers['x-api-key'], 'key');
  });

  test('takes the whole length from the range answer', () async {
    expect(
      await probe(
        () => reply(
          206,
          headers: {
            'content-range': 'bytes 0-0/4080218931',
            'content-type': 'video/mp4',
          },
          length: 1,
        ),
      ),
      (length: 4080218931, refused: false),
    );
  });

  test('a server that ignores the range says it, its body unread', () async {
    var cancelled = false;
    late StreamController<List<int>> body;
    body = StreamController<List<int>>(onCancel: () => cancelled = true);
    addTearDown(body.close);
    expect(
      await probe(
        () => reply(
          200,
          headers: {'content-type': 'video/mp4'},
          length: 900,
          body: body.stream,
        ),
      ),
      (length: 900, refused: false),
    );
    expect(cancelled, isTrue);
  });

  test('a refusal is told apart from no answer', () async {
    for (final status in [401, 403, 404]) {
      expect(await probe(() => reply(status)), (
        length: null,
        refused: true,
      ), reason: '$status');
    }
    expect(await probe(() => reply(500)), (length: null, refused: false));
  });

  test('a page or JSON in place of a video is a refusal', () async {
    for (final type in ['application/json; charset=utf-8', 'text/html']) {
      expect(await probe(() => reply(200, headers: {'content-type': type})), (
        length: null,
        refused: true,
      ), reason: type);
    }
  });

  test('an unknown total is no length', () async {
    expect(
      await probe(() => reply(206, headers: {'content-range': 'bytes 0-0/*'})),
      (length: null, refused: false),
    );
  });

  test('no network and a silent server are no length', () async {
    expect(await probe(() => throw const SocketException('down')), (
      length: null,
      refused: false,
    ));
    expect(
      await probeVideoSize(
        MockClient.streaming(
          (_, _) => Completer<http.StreamedResponse>().future,
        ),
        url,
        timeout: const Duration(milliseconds: 10),
      ),
      (length: null, refused: false),
    );
  });

  test('an answer that comes too late is let go unread', () async {
    final answer = Completer<http.StreamedResponse>();
    var cancelled = false;
    final body = StreamController<List<int>>(onCancel: () => cancelled = true);
    addTearDown(() => unawaited(body.close()));
    expect(
      await probeVideoSize(
        MockClient.streaming((_, _) => answer.future),
        url,
        timeout: const Duration(milliseconds: 10),
      ),
      (length: null, refused: false),
    );

    // The whole video, from a server that ignores the range.
    answer.complete(reply(200, length: 900, body: body.stream));
    await pumpEventQueue();
    expect(cancelled, isTrue);
  });
}
