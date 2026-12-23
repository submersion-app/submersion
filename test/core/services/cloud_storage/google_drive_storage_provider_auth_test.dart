import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as gauth;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/desktop_oauth_authenticator.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_drive_authenticator.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_drive_client_config.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_sign_in_authenticator.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/keychain_gated_authenticator.dart';
import 'package:submersion/core/services/cloud_storage/google_drive_storage_provider.dart';

import '../../../helpers/google_auth_client.dart';

/// Exercises the provider through the [GoogleDriveAuthenticator] seam: auth
/// delegation, the 401 retry, and error mapping. The transfer paths that take
/// a file path are covered separately in
/// google_drive_storage_provider_test.dart, which injects a DriveApi directly.
class _FakeAuthenticator implements GoogleDriveAuthenticator {
  _FakeAuthenticator(this._client);

  http.Client? _client;
  int authenticateCalls = 0;
  int silentAuthCalls = 0;
  int authFailures = 0;
  bool silentAuthResult = true;

  @override
  bool lastSilentAuthThrew = false;
  bool signedOut = false;

  /// When set, a successful silent re-auth publishes this client, the way a
  /// real re-auth replaces the one that failed.
  http.Client? silentAuthClient;

  @override
  http.Client? get authClient => _client;

  /// Swaps the published client, the way a re-auth does.
  set authClient(http.Client? client) => _client = client;

  @override
  Future<void> authenticate({String? expectedAccount}) async {
    authenticateCalls++;
    this.expectedAccount = expectedAccount;
  }

  String? expectedAccount;

  @override
  Future<bool> attemptSilentAuth() async {
    silentAuthCalls++;
    if (silentAuthResult && silentAuthClient != null) {
      _client = silentAuthClient;
    }
    return silentAuthResult;
  }

  @override
  Future<void> handleAuthFailure() async => authFailures++;

  @override
  Future<void> signOut() async {
    signedOut = true;
    _client = null;
  }

  @override
  Future<String?> get userEmail async => 'diver@example.com';
}

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

/// Minimal fake Drive v3 backend. List responses are keyed by a substring
/// of the q query parameter (folder lookups contain the folder mimeType,
/// file lookups contain the file name).
class _FakeDrive {
  final List<http.Request> requests = [];
  final Map<String, List<Map<String, Object?>>> listResponses = {};
  int failuresRemaining = 0;
  int failureStatus = 401;
  String failureReason = 'authError';
  Map<String, String> failureHeaders = const {};

  MockClient client() => MockClient((request) async {
    requests.add(request);
    if (failuresRemaining > 0) {
      failuresRemaining--;
      return http.Response(
        jsonEncode({
          'error': {
            'code': failureStatus,
            'message': 'fake failure',
            'errors': [
              {'reason': failureReason, 'message': 'fake failure'},
            ],
          },
        }),
        failureStatus,
        headers: {..._jsonHeaders, ...failureHeaders},
      );
    }
    final path = request.url.path;
    if (request.method == 'GET' && path == '/drive/v3/files') {
      final q = request.url.queryParameters['q'] ?? '';
      for (final entry in listResponses.entries) {
        if (q.contains(entry.key)) {
          return http.Response(
            jsonEncode({'files': entry.value}),
            200,
            headers: _jsonHeaders,
          );
        }
      }
      return http.Response(
        jsonEncode({'files': <Object?>[]}),
        200,
        headers: _jsonHeaders,
      );
    }
    if (request.method == 'POST' && path == '/upload/drive/v3/files') {
      return http.Response(
        jsonEncode({'id': 'created-1', 'name': 'created'}),
        200,
        headers: _jsonHeaders,
      );
    }
    if ((request.method == 'PATCH' || request.method == 'PUT') &&
        path.startsWith('/upload/drive/v3/files/')) {
      return http.Response(
        jsonEncode({'id': path.split('/').last, 'name': 'updated'}),
        200,
        headers: _jsonHeaders,
      );
    }
    if (request.method == 'POST' && path == '/drive/v3/files') {
      return http.Response(
        jsonEncode({'id': 'folder-created-1', 'name': 'Submersion Sync'}),
        200,
        headers: _jsonHeaders,
      );
    }
    if (request.method == 'GET' && path.startsWith('/drive/v3/files/')) {
      if (request.url.queryParameters['alt'] == 'media') {
        return http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-type': 'application/octet-stream'},
        );
      }
      return http.Response(
        jsonEncode({
          'id': path.split('/').last,
          'name': 'meta.json',
          'modifiedTime': '2026-07-02T10:00:00.000Z',
          'size': '3',
        }),
        200,
        headers: _jsonHeaders,
      );
    }
    if (request.method == 'DELETE') {
      return http.Response('', 204);
    }
    return http.Response('unexpected ${request.method} $path', 500);
  });
}

const _folderQueryKey = "mimeType = 'application/vnd.google-apps.folder'";

void main() {
  late _FakeDrive drive_;
  late _FakeAuthenticator auth;
  late GoogleDriveStorageProvider provider;

  setUp(() {
    drive_ = _FakeDrive();
    drive_.listResponses[_folderQueryKey] = [
      {'id': 'folder-7', 'name': 'Submersion Sync'},
    ];
    auth = _FakeAuthenticator(drive_.client());
    provider = GoogleDriveStorageProvider(authenticator: auth);
  });

  test('isAvailable is platform + desktop-config gated', () async {
    final expected = (Platform.isWindows || Platform.isLinux)
        ? GoogleDriveClientConfig.hasDesktopClient
        : true;
    expect(await provider.isAvailable(), expected);
  });

  test('authenticateAs hands the expected account to the sign-in', () async {
    final auth = _FakeAuthenticator(null);
    final provider = GoogleDriveStorageProvider(authenticator: auth);

    // No client comes back from the fake, which is the provider's own error;
    // what this pins is what the authenticator was asked for.
    await expectLater(
      provider.authenticateAs('diver@example.com'),
      throwsA(isA<CloudStorageException>()),
    );

    expect(auth.expectedAccount, 'diver@example.com');
  });

  test('isAuthenticated delegates to silent auth when no client yet', () async {
    final unauthenticated = GoogleDriveStorageProvider(
      authenticator: _FakeAuthenticator(null)..silentAuthResult = false,
    );
    expect(await unauthenticated.isAuthenticated(), isFalse);
  });

  test('a swapped auth client rebuilds the Drive api', () async {
    // The api cache was keyed on nothing: it was dropped only when authClient
    // read back NULL, never when it read back a DIFFERENT client. A re-auth
    // closes the old client, so the cached api went on sending through a
    // closed transport -- "HTTP request failed. Client is already closed." on
    // every Drive call for the rest of the process, with isAuthenticated()
    // still answering true.
    await provider.listFiles(folderId: 'folder-7');
    expect(drive_.requests, isNotEmpty);

    final reauthenticated = _FakeDrive();
    auth.authClient = reauthenticated.client();

    await provider.listFiles(folderId: 'folder-7');

    expect(
      reauthenticated.requests,
      isNotEmpty,
      reason: 'the api must follow the authenticator to the new client',
    );
  });

  test('getUserEmail delegates to the authenticator', () async {
    expect(await provider.getUserEmail(), 'diver@example.com');
  });

  test('mediaHttpClient yields the authenticated client', () async {
    expect(await provider.mediaHttpClient(), isNotNull);
  });

  test('mediaHttpClient returns null when no session can be built', () async {
    final offline = GoogleDriveStorageProvider(
      authenticator: _FakeAuthenticator(null)..silentAuthResult = false,
    );
    expect(await offline.mediaHttpClient(), isNull);
  });

  test('a fresh process re-authenticates silently without authenticate()', () {
    // Cold-launch regression guard. isSyncAvailable() -> isAuthenticated() is
    // the FIRST thing sync does after a restart, with no authenticate() call
    // in this process. An in-process opt-in flag here would report sync as
    // unauthenticated after every launch, which is checklist item 2.
    return expectLater(
      GoogleDriveStorageProvider(
        authenticator: _FakeAuthenticator(drive_.client()),
      ).isAuthenticated(),
      completion(isTrue),
    );
  });

  test('an injected DriveApi outranks the authenticator client', () async {
    // The transfer tests construct a provider with no usable authenticator;
    // injection has to win or every call would throw "Not authenticated".
    final injected = GoogleDriveStorageProvider(
      authenticator: _FakeAuthenticator(null)..silentAuthResult = false,
    )..debugSetDriveApi(drive.DriveApi(drive_.client()));

    expect(await injected.getFileInfo('file-1'), isNotNull);
  });

  test('upload creates a new file when none exists by that name', () async {
    final result = await provider.uploadFile(
      Uint8List.fromList([1, 2]),
      'ssv1.dev.cs.000001.json',
    );
    expect(result.fileId, 'created-1');
    expect(
      drive_.requests.any(
        (r) => r.method == 'POST' && r.url.path == '/upload/drive/v3/files',
      ),
      isTrue,
    );
  });

  test('upload updates in place when the name already exists', () async {
    drive_.listResponses["name = 'ssv1.dev.manifest.json'"] = [
      {'id': 'existing-9', 'name': 'ssv1.dev.manifest.json'},
    ];
    final result = await provider.uploadFile(
      Uint8List.fromList([1, 2]),
      'ssv1.dev.manifest.json',
    );
    expect(result.fileId, 'existing-9');
    expect(
      drive_.requests.any(
        (r) => r.url.path == '/upload/drive/v3/files/existing-9',
      ),
      isTrue,
    );
  });

  test('the sync folder id is cached across calls', () async {
    await provider.uploadFile(Uint8List.fromList([1]), 'a.json');
    await provider.uploadFile(Uint8List.fromList([2]), 'b.json');
    final folderQueries = drive_.requests.where(
      (r) => (r.url.queryParameters['q'] ?? '').contains(_folderQueryKey),
    );
    expect(folderQueries, hasLength(1));
  });

  test('a new sign-in looks the sync folder up again', () async {
    // The recovery from a refused grant drops it without a signOut, and the
    // diver may then pick another account, whose appDataFolder does not hold
    // the folder this one cached.
    expect(await provider.getOrCreateSyncFolder(), 'folder-7');
    drive_.listResponses[_folderQueryKey] = [
      {'id': 'folder-8', 'name': 'Submersion Sync'},
    ];

    await provider.authenticate();

    expect(await provider.getOrCreateSyncFolder(), 'folder-8');
  });

  test('download returns the file bytes', () async {
    final bytes = await provider.downloadFile('file-1');
    expect(bytes, Uint8List.fromList([1, 2, 3]));
  });

  test('listFiles maps Drive results to CloudFileInfo', () async {
    drive_.listResponses['ssv1.'] = [
      {
        'id': 'f1',
        'name': 'ssv1.dev.cs.000001.json',
        'modifiedTime': '2026-07-01T00:00:00.000Z',
        'size': '10',
      },
    ];
    final files = await provider.listFiles(namePattern: 'ssv1.');
    expect(files, hasLength(1));
    expect(files.single.id, 'f1');
    expect(files.single.sizeBytes, 10);
  });

  test('deleteFile issues a DELETE', () async {
    await provider.deleteFile('f1');
    expect(drive_.requests.last.method, 'DELETE');
    expect(drive_.requests.last.url.path, '/drive/v3/files/f1');
  });

  test('a 401 triggers one silent re-auth and a retry', () async {
    drive_.failuresRemaining = 1;
    final files = await provider.listFiles(namePattern: 'ssv1.');
    expect(files, isEmpty);
    expect(auth.authFailures, 1);
    expect(auth.silentAuthCalls, 1);
  });

  test('a 401 with failed re-auth surfaces a sign-in-again error', () async {
    drive_.failuresRemaining = 1;
    auth.silentAuthResult = false;
    await expectLater(
      provider.listFiles(namePattern: 'ssv1.'),
      throwsA(
        isA<CloudStorageException>().having(
          (e) => e.message,
          'message',
          contains('sign in'),
        ),
      ),
    );
  });

  test('a rejection with no client captured still refreshes', () async {
    // The client was installed after the call looked (another caller's
    // silent auth landed in between). Not knowing which client was refused
    // must not count as "already replaced": that skipped the refresh and
    // retried on the same dead token.
    final lateAuth = _LateInstallAuthenticator(drive_.client());
    drive_.failuresRemaining = 1;

    await GoogleDriveStorageProvider(authenticator: lateAuth).deleteFile('f1');

    expect(lateAuth.authFailures, 1);
    expect(lateAuth.silentAuthCalls, 1);
  });

  test('concurrent 401s share one re-auth', () async {
    // The token expires for every in-flight request at once. A re-auth per
    // caller let the later one close the client the earlier had just
    // installed, so the earlier retry died with "Client is already closed".
    drive_.failuresRemaining = 2;
    auth.silentAuthClient = drive_.client();

    final results = await Future.wait([
      provider.listFiles(namePattern: 'ssv1.'),
      provider.listFiles(namePattern: 'ssv1.'),
    ]);

    expect(results, [isEmpty, isEmpty]);
    expect(auth.authFailures, 1);
    expect(auth.silentAuthCalls, 1);
  });

  group('mediaAuthRejected', () {
    test('re-authorizes the rejected media client', () async {
      final rejected = auth.authClient!;
      final fresh = drive_.client();
      auth.silentAuthClient = fresh;

      expect(await provider.mediaAuthRejected(rejected), isTrue);
      expect(auth.authFailures, 1);
      expect(await provider.mediaHttpClient(), same(fresh));
    });

    test('leaves a client that was already replaced alone', () async {
      // A sync call refreshed the token first; the media store's stale
      // rejection must not tear the fresh client down again.
      final stale = drive_.client();

      expect(await provider.mediaAuthRejected(stale), isTrue);
      expect(auth.authFailures, 0);
      expect(auth.silentAuthCalls, 0);
    });

    test('reports a failed re-auth', () async {
      auth.silentAuthResult = false;

      expect(await provider.mediaAuthRejected(auth.authClient!), isFalse);
    });
  });

  test('a 401 that survives re-auth asks to sign in again', () async {
    // The retry's token was rejected as well. Surfacing the raw Drive error
    // left the diver looking at "invalid credentials" with no hint that a
    // sign-in would fix it (#3602). The client is dropped again so the next
    // sync starts from a fresh authorization.
    drive_.failuresRemaining = 2;
    await expectLater(
      provider.listFiles(namePattern: 'ssv1.'),
      throwsA(
        isA<CloudStorageException>().having(
          (e) => e.message,
          'message',
          contains('sign in'),
        ),
      ),
    );
    expect(auth.authFailures, 2);
  });

  // Every client the authenticators publish is a googleapis_auth client, and
  // that client raises AccessDeniedException itself for any response carrying
  // www-authenticate, before the Drive API sees a status. Google sends that
  // header on both of these, so a bare MockClient would test a path production
  // never takes.
  group('rejections raised by the real auth client', () {
    setUp(() {
      auth = _FakeAuthenticator(googleAuthClient(drive_.client()));
      provider = GoogleDriveStorageProvider(authenticator: auth);
    });

    group('an expired token', () {
      setUp(() {
        drive_.failureHeaders = const {
          'www-authenticate':
              'Bearer realm="https://accounts.google.com/", '
              'error="invalid_token"',
        };
      });

      test('triggers one silent re-auth and a retry', () async {
        drive_.failuresRemaining = 1;
        expect(await provider.listFiles(namePattern: 'ssv1.'), isEmpty);
        expect(auth.authFailures, 1);
        expect(auth.silentAuthCalls, 1);
      });

      test('that survives re-auth asks to sign in again', () async {
        drive_.failuresRemaining = 2;
        await expectLater(
          provider.listFiles(namePattern: 'ssv1.'),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e.displayMessage,
              'displayMessage',
              allOf(contains('sign in'), isNot(contains('www-authenticate'))),
            ),
          ),
        );
        expect(auth.authFailures, 2);
      });

      test('that survives re-auth counts as a refusal', () async {
        drive_.failuresRemaining = 2;
        await expectLater(
          provider.listFiles(namePattern: 'ssv1.'),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e.accessRefused,
              'accessRefused',
              isTrue,
            ),
          ),
        );
      });

      test('with a refresh that throws is neither refused nor raw', () async {
        // A dropped network fails the refresh too, so this says nothing about
        // the account, and the header must stay off the screen on this path
        // as well.
        auth
          ..silentAuthResult = false
          ..lastSilentAuthThrew = true;
        drive_.failuresRemaining = 1;

        await expectLater(
          provider.listFiles(namePattern: 'ssv1.'),
          throwsA(
            isA<CloudStorageException>()
                .having((e) => e.accessRefused, 'accessRefused', isFalse)
                .having(
                  (e) => e.displayMessage,
                  'displayMessage',
                  isNot(contains('www-authenticate')),
                ),
          ),
        );
      });

      test('during an upload lookup is not read as a missing file', () async {
        // Masked as "not found", the retry-free path went on to create a
        // second file of the same name beside the one it failed to see.
        drive_.listResponses["name = 'ssv1.dev.manifest.json'"] = [
          {'id': 'existing-9', 'name': 'ssv1.dev.manifest.json'},
        ];
        drive_.failuresRemaining = 1;

        // A folder id skips the sync folder query, so the rejection lands on
        // the name lookup itself.
        final result = await provider.uploadFile(
          Uint8List.fromList([1, 2]),
          'ssv1.dev.manifest.json',
          folderId: 'folder-7',
        );

        expect(result.fileId, 'existing-9');
        expect(auth.silentAuthCalls, 1);
        expect(
          drive_.requests.any(
            (r) => r.method == 'POST' && r.url.path == '/upload/drive/v3/files',
          ),
          isFalse,
        );
      });
    });

    group('a token without the Drive scope', () {
      setUp(() {
        drive_
          ..failureStatus = 403
          ..failureHeaders = const {
            'www-authenticate':
                'Bearer realm="https://accounts.google.com/", '
                'error="insufficient_scope", '
                'scope="https://www.googleapis.com/auth/drive.appdata"',
          };
      });

      final asksForTheDriveBox = isA<CloudStorageException>()
          .having((e) => e.message, 'message', contains('Google Drive box'))
          // The screen shows the message and displayMessage adds the cause, so
          // a cause here would put the raw header back in front of the diver.
          .having((e) => e.cause, 'cause', isNull);

      test('asks for Drive access instead of showing the raw 403', () async {
        drive_.failuresRemaining = 1;
        await expectLater(
          provider.getOrCreateSyncFolder(),
          throwsA(asksForTheDriveBox),
        );
      });

      test('counts as a refusal, so the error offers Sign in again', () async {
        // Read as anything else, sync files this as a network failure and the
        // diver is told to check a connection that is fine (issue #3811).
        drive_.failuresRemaining = 1;
        await expectLater(
          provider.getOrCreateSyncFolder(),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e.accessRefused,
              'accessRefused',
              isTrue,
            ),
          ),
        );
      });

      test('drops the grant, which a retry could never fix', () async {
        drive_.failuresRemaining = 1;
        await expectLater(
          provider.getOrCreateSyncFolder(),
          throwsA(isA<CloudStorageException>()),
        );
        expect(auth.authFailures, 1);
        expect(auth.silentAuthCalls, 0);
        expect(drive_.requests, hasLength(1));
      });

      test('is caught on the retry after a refresh as well', () async {
        // Re-authorizing an expired token can come back with less than the
        // old grant had, so the retry needs the same classification.
        var calls = 0;
        final client = googleAuthClient(
          MockClient((request) async {
            calls++;
            return http.Response(
              '',
              calls == 1 ? 401 : 403,
              headers: {
                'www-authenticate': calls == 1
                    ? 'Bearer error="invalid_token"'
                    : 'Bearer error="insufficient_scope"',
              },
            );
          }),
        );
        auth = _FakeAuthenticator(client);
        provider = GoogleDriveStorageProvider(authenticator: auth);

        await expectLater(
          provider.listFiles(namePattern: 'ssv1.'),
          throwsA(asksForTheDriveBox),
        );
        expect(auth.authFailures, 2);
      });
    });
  });

  // The desktop loopback client refreshes its access token lazily, on the
  // first request, and a revoked or expired grant fails that refresh with an
  // OAuth invalid_grant rather than a Drive 401. It must still be treated as
  // a dead sign-in: cleared, and reported as one, or every later sync fails
  // the same way with a generic "List files failed" (issue #2332).
  group('a rejected token refresh', () {
    GoogleDriveStorageProvider refreshFailing(
      _FakeAuthenticator authenticator,
    ) => GoogleDriveStorageProvider(authenticator: authenticator);

    gauth.ServerRequestFailedException refreshError(String error) =>
        gauth.ServerRequestFailedException(
          'Failed to obtain access credentials. Error: $error',
          statusCode: 400,
          responseContent: {
            'error': error,
            'error_description': 'Token has been expired or revoked.',
          },
        );

    test('a refresh that fails on an outage is not a refusal', () async {
      final failingAuth =
          _FakeAuthenticator(
              MockClient((_) async => throw refreshError('invalid_grant')),
            )
            ..silentAuthResult = false
            ..lastSilentAuthThrew = true;

      await expectLater(
        refreshFailing(failingAuth).listFiles(namePattern: 'ssv1.'),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.accessRefused,
            'accessRefused',
            isFalse,
          ),
        ),
      );
    });

    test('invalid_grant clears the grant and asks to sign in again', () async {
      final failingAuth = _FakeAuthenticator(
        MockClient((_) async => throw refreshError('invalid_grant')),
      )..silentAuthResult = false;

      await expectLater(
        refreshFailing(failingAuth).listFiles(namePattern: 'ssv1.'),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('sign in'),
          ),
        ),
      );
      expect(failingAuth.authFailures, 1);
    });

    test('invalid_grant retries once when a silent re-auth recovers', () async {
      // The silent re-auth installs a working client, as a mobile
      // google_sign_in re-auth would.
      final recovering = _FakeAuthenticator(
        MockClient((_) async => throw refreshError('invalid_grant')),
      )..silentAuthClient = drive_.client();

      final files = await refreshFailing(
        recovering,
      ).listFiles(namePattern: 'ssv1.');

      expect(files, isEmpty);
      expect(recovering.authFailures, 1);
    });

    test('any other token-endpoint failure keeps the grant', () async {
      // A 5xx or a malformed response from Google's token endpoint is a
      // transient outage, not a revoked grant: signing the user out over it
      // would turn a blip into a forced re-login.
      final failingAuth = _FakeAuthenticator(
        MockClient(
          (_) async => throw gauth.ServerRequestFailedException(
            'Failed to obtain access credentials.',
            statusCode: 503,
            responseContent: 'unavailable',
          ),
        ),
      );

      await expectLater(
        refreshFailing(failingAuth).listFiles(namePattern: 'ssv1.'),
        throwsA(isA<CloudStorageException>()),
      );
      expect(failingAuth.authFailures, 0);
    });
  });

  test('quota exhaustion maps to a storage-is-full error', () async {
    drive_.failuresRemaining = 1;
    drive_.failureStatus = 403;
    drive_.failureReason = 'storageQuotaExceeded';
    await expectLater(
      provider.listFiles(namePattern: 'ssv1.'),
      throwsA(
        isA<CloudStorageException>().having(
          (e) => e.message,
          'message',
          contains('storage is full'),
        ),
      ),
    );
  });

  group('authenticate', () {
    test('delegates and binds a DriveApi to the fresh client', () async {
      await provider.authenticate();

      expect(auth.authenticateCalls, 1);
      // Proven by the api actually working, not by inspecting private state.
      expect(await provider.getFileInfo('file-1'), isNotNull);
    });

    test('throws when sign-in yields no authorized client', () async {
      final clientless = GoogleDriveStorageProvider(
        authenticator: _FakeAuthenticator(null),
      );

      await expectLater(
        clientless.authenticate(),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('did not produce an authorized client'),
          ),
        ),
      );
    });
  });

  group('transport failures map to CloudStorageException', () {
    /// A provider whose every Drive call fails with a non-auth transport
    /// error, exercising each operation's generic catch + _mapDriveError.
    GoogleDriveStorageProvider failing() => GoogleDriveStorageProvider(
      authenticator: _FakeAuthenticator(
        MockClient((_) async => http.Response('upstream exploded', 500)),
      ),
    );

    test('listFiles', () async {
      await expectLater(
        failing().listFiles(folderId: 'folder-7'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('deleteFile', () async {
      await expectLater(
        failing().deleteFile('f1'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('createFolder', () async {
      await expectLater(
        failing().createFolder('Submersion Sync'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('getOrCreateSyncFolder', () async {
      await expectLater(
        failing().getOrCreateSyncFolder(),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('uploadFile', () async {
      await expectLater(
        failing().uploadFile(Uint8List.fromList([1]), 'a.json'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    test('downloadFile', () async {
      await expectLater(
        failing().downloadFile('file-1'),
        throwsA(isA<CloudStorageException>()),
      );
    });

    // Sync reads the cause to report a missed HTTP deadline as a timeout
    // rather than as a generic listing failure (#2332).
    test('a request timeout survives as the cause', () async {
      final timingOut = GoogleDriveStorageProvider(
        authenticator: _FakeAuthenticator(
          MockClient((_) async => throw TimeoutException('response')),
        ),
      );
      await expectLater(
        timingOut.listFiles(folderId: 'folder-7'),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.cause,
            'cause',
            isA<TimeoutException>(),
          ),
        ),
      );
    });

    test('fileExists reports false rather than throwing', () async {
      expect(await failing().fileExists('file-1'), isFalse);
    });

    test(
      'createFolder maps a full-quota 403 to a storage-is-full error',
      () async {
        drive_.failuresRemaining = 1;
        drive_.failureStatus = 403;
        drive_.failureReason = 'storageQuotaExceeded';

        await expectLater(
          provider.createFolder('Submersion Sync'),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e.message,
              'message',
              contains('storage is full'),
            ),
          ),
        );
      },
    );
  });

  test('signOut resets provider caches and delegates', () async {
    await provider.uploadFile(Uint8List.fromList([1]), 'a.json');
    await provider.signOut();
    expect(auth.signedOut, isTrue);
    expect(await provider.getFileInfo('x'), isNull);
  });

  group('default authenticator selection', () {
    test('Windows/Linux get the loopback flow outright', () {
      expect(
        GoogleDriveStorageProvider.authenticatorFor(
          isLoopbackPlatform: true,
          isMacOS: false,
        ),
        isA<DesktopOAuthAuthenticator>(),
      );
    });

    test('iOS and Android get google_sign_in outright', () {
      expect(
        GoogleDriveStorageProvider.authenticatorFor(
          isLoopbackPlatform: false,
          isMacOS: false,
        ),
        isA<GoogleSignInAuthenticator>(),
      );
    });

    test('a browser gets google_sign_in whatever OS it runs on (#4121)', () {
      // The web variant of the host platform reports the OS of the browser,
      // so a Windows browser would otherwise be handed the loopback flow,
      // which needs a local listener a page cannot open.
      expect(
        GoogleDriveStorageProvider.authenticatorFor(
          isWeb: true,
          isLoopbackPlatform: true,
          isMacOS: false,
        ),
        isA<GoogleSignInAuthenticator>(),
      );
    });

    test('macOS defers the choice to the keychain gate', () {
      // Neither flow works on every macOS build: google_sign_in needs the
      // data-protection keychain the Developer ID DMG cannot reach, and the
      // loopback listener needs the sandbox to be off. Only a runtime probe
      // can tell the two builds apart.
      expect(
        GoogleDriveStorageProvider.authenticatorFor(
          isLoopbackPlatform: false,
          isMacOS: true,
        ),
        isA<KeychainGatedAuthenticator>(),
      );
    });

    test('an isolated macOS run with the desktop client takes the browser '
        'flow', () {
      // google_sign_in keeps its account in a keychain item shared with the
      // release app; the loopback flow's tokens go through the prefixed
      // secure storage instead.
      expect(
        GoogleDriveStorageProvider.authenticatorFor(
          isLoopbackPlatform: false,
          isMacOS: true,
          isIsolatedRun: true,
          hasDesktopClient: true,
        ),
        isA<DesktopOAuthAuthenticator>(),
      );
    });

    test('an isolated macOS run without the desktop client keeps the gate', () {
      // The isolated google_sign_in stand-in then answers, and explains.
      expect(
        GoogleDriveStorageProvider.authenticatorFor(
          isLoopbackPlatform: false,
          isMacOS: true,
          isIsolatedRun: true,
        ),
        isA<KeychainGatedAuthenticator>(),
      );
    });
  });
}

/// Reports no client on its first read only, the way a provider sees the
/// session when another caller's silent auth installs it a moment later.
class _LateInstallAuthenticator extends _FakeAuthenticator {
  _LateInstallAuthenticator(super.client);

  bool _read = false;

  @override
  http.Client? get authClient {
    if (!_read) {
      _read = true;
      return null;
    }
    return super.authClient;
  }
}
