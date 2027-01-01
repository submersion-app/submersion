import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as gauth;
import 'package:http/http.dart' as http;

import 'package:submersion/core/services/cloud_storage/http_timeouts.dart';
import 'package:submersion/core/services/media_store/google_drive_media_object_store.dart';

import '../../../../helpers/google_auth_client.dart';

/// How Drive requests look on the wire, against a real `dart:io` transport
/// (issue #6300).
///
/// googleapis_auth copies every request it authorizes. While it dropped the
/// content length, `IOClient` framed each one as chunked, GETs included. A
/// server that has already answered a GET reads the leftover `0\r\n\r\n` as
/// the next request and rejects it, and that 400 reached the app as the reply
/// to a later request. A MockClient sits above the framing and cannot see it.
void main() {
  late HttpServer server;
  late List<({String method, bool chunked})> received;

  setUp(() async {
    received = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      received.add((
        method: request.method,
        chunked: request.headers.chunkedTransferEncoding,
      ));
      await request.drain<void>();
      final isList = request.uri.path == '/drive/v3/files';
      request.response
        ..headers.contentType = ContentType.json
        ..write(isList ? '{"files":[{"id":"f1","name":"n"}]}' : '{}');
      await request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  String base() => 'http://127.0.0.1:${server.port}';

  /// As GoogleSignInAuthenticator builds it.
  http.Client signInClient() =>
      TimeoutHttpClient(googleAuthClient(http.Client()));

  /// As DesktopOAuthAuthenticator builds it.
  http.Client desktopClient() => gauth.autoRefreshingClient(
    gauth.ClientId('id', 'secret'),
    gauth.AccessCredentials(
      gauth.AccessToken(
        'Bearer',
        'token',
        DateTime.now().toUtc().add(const Duration(hours: 1)),
      ),
      'refresh',
      const [],
    ),
    TimeoutHttpClient.overSockets(),
  );

  for (final (name, build) in [
    ('google_sign_in', signInClient),
    ('desktop OAuth', desktopClient),
  ]) {
    test('the media store sends no chunked request over the $name '
        'client', () async {
      final client = build();
      addTearDown(client.close);
      final store = GoogleDriveMediaObjectStore.withClient(
        client,
        apiBase: base(),
      );

      await store.getBytes('smv1/store.json');
      await store.delete('smv1/objects/aa/x.bin');

      expect(received.map((r) => r.method), contains('DELETE'));
      expect(received.where((r) => r.chunked), isEmpty);
    });

    test('sync and backups send no chunked request over the $name '
        'client', () async {
      final client = build();
      addTearDown(client.close);
      final api = drive.DriveApi(client, rootUrl: '${base()}/');

      await api.files.list();
      await api.files.delete('f1');

      expect(received.map((r) => r.method), ['GET', 'DELETE']);
      expect(received.where((r) => r.chunked), isEmpty);
    });
  }
}
