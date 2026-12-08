import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/network/platform_http_client.dart';
import 'package:submersion/features/maps/data/services/tile_deadline_client.dart';

/// The deadlines against a real `dart:io` transport and a loopback server
/// that stalls, proving the connection itself is closed (issue #5442), not
/// only that the caller stops waiting.
void main() {
  late ServerSocket server;
  late Completer<void> clientClosed;

  /// Accepts one connection, reads the request, sends [reply] (nothing when
  /// empty) and then goes quiet, as a socket on a dropped network does.
  Future<void> serve(String reply) async {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    clientClosed = Completer<void>();
    server.listen((socket) {
      var replied = false;
      socket.listen(
        (_) {
          if (!replied && reply.isNotEmpty) {
            replied = true;
            socket.write(reply);
          }
        },
        onDone: () {
          if (!clientClosed.isCompleted) clientClosed.complete();
          socket.destroy();
        },
        onError: (Object _) {
          if (!clientClosed.isCompleted) clientClosed.complete();
        },
      );
    });
  }

  tearDown(() => server.close());

  TileDeadlineClient client() => TileDeadlineClient(
    createPlatformHttpClient(connectionTimeout: const Duration(seconds: 5)),
    responseTimeout: const Duration(milliseconds: 300),
    idleTimeout: const Duration(milliseconds: 300),
    connectTimeout: const Duration(seconds: 5),
  );

  Uri tileUrl() => Uri.parse('http://127.0.0.1:${server.port}/4/5/6.png');

  test('headers that never arrive close the connection', () async {
    await serve('');

    await expectLater(
      client().get(tileUrl()),
      throwsA(isA<TimeoutException>()),
    );
    await clientClosed.future.timeout(const Duration(seconds: 5));
  });

  test('a body that stalls closes the connection', () async {
    await serve(
      'HTTP/1.1 200 OK\r\n'
      'Content-Type: image/png\r\n'
      'Content-Length: 1000\r\n'
      '\r\n'
      'partial',
    );

    await expectLater(
      client().get(tileUrl()),
      throwsA(isA<TimeoutException>()),
    );
    await clientClosed.future.timeout(const Duration(seconds: 5));
  });
}
