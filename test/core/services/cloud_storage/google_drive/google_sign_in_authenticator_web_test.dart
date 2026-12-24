import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// The app-facing google_sign_in package is driven indirectly here: the
// authenticator talks to GoogleSignIn.instance, which delegates to whatever
// GoogleSignInPlatform.instance is set to. Only the platform interface needs
// importing (it re-exports the exception and result types used below).
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_drive_errors.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_sign_in_authenticator.dart';
import 'package:submersion/core/services/cloud_storage/http_timeouts.dart';
import 'package:submersion_google_sign_in_web/deferred_google_sign_in.dart';

import '../../../../support/fake_google_sign_in_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeGoogleSignInPlatform platform;
  late GoogleSignInPlatform originalPlatform;

  setUp(() {
    platform = FakeGoogleSignInPlatform();
    originalPlatform = GoogleSignInPlatform.instance;
    GoogleSignInPlatform.instance = platform;
  });

  tearDown(() {
    GoogleSignInPlatform.instance = originalPlatform;
    GoogleSignInAuthenticator.resetPageClientId();
  });

  group('in a browser (#4121)', () {
    const clientId = '433819313354-abc123def.apps.googleusercontent.com';

    // Against the real web plugin's surface: no authenticate(), and One
    // Tap only through events. The Drive About resource names the account.
    MockClient driveAbout(String email) => MockClient((request) async {
      if (request.url.host == 'www.googleapis.com' &&
          request.url.path == '/drive/v3/about') {
        return http.Response(
          jsonEncode({
            'user': {'emailAddress': email},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not served by this test', 404);
    });

    GoogleSignInAuthenticator webAuth(String email) =>
        GoogleSignInAuthenticator(
          isWeb: true,
          webClientId: () async => clientId,
          baseClient: () => driveAbout(email),
        );

    test('initialize carries the stored web client id', () async {
      platform.webPlugin = true;
      final web = webAuth('a@b.c');
      expect(await web.attemptSilentAuth(), isTrue);
      expect(await web.userEmail, 'a@b.c');
      expect(platform.initCalls.single.clientId, clientId);
      expect(platform.initCalls.single.serverClientId, isNull);
    });

    test('records the id the page started with (#4167)', () async {
      platform.webPlugin = true;
      expect(GoogleSignInAuthenticator.pageClientId, isNull);
      await webAuth('a@b.c').attemptSilentAuth();
      expect(GoogleSignInAuthenticator.pageClientId, clientId);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(googlePageClientIdProvider)(), clientId);
    });

    // A tap that arrives while Google's script loads shares that start, so
    // an id changed meanwhile already needs a reload.
    test('records it while the SDK is still starting (#4167)', () async {
      platform.webPlugin = true;
      final gate = platform.initGate = Completer<void>();
      final silent = webAuth('a@b.c').attemptSilentAuth();
      await pumpEventQueue();
      expect(GoogleSignInAuthenticator.pageClientId, clientId);
      gate.complete();
      await silent;
    });

    // The next try starts the SDK anew, with the id stored by then.
    test('a start that failed holds no id (#4168)', () async {
      const changed = '99-other.apps.googleusercontent.com';
      platform.webPlugin = true;
      platform.initError = const GoogleScriptNotLoaded();
      var stored = clientId;
      final web = GoogleSignInAuthenticator(
        isWeb: true,
        webClientId: () async => stored,
        baseClient: () => driveAbout('a@b.c'),
      );
      expect(await web.attemptSilentAuth(), isFalse);
      expect(GoogleSignInAuthenticator.pageClientId, isNull);

      stored = changed;
      platform.initError = null;
      expect(await web.attemptSilentAuth(), isTrue);
      expect(platform.initCalls.last.clientId, changed);
      expect(GoogleSignInAuthenticator.pageClientId, changed);
    });

    test(
      'a second authenticator the SDK refuses keeps the id (#4168)',
      () async {
        platform.webPlugin = true;
        await webAuth('a@b.c').attemptSilentAuth();
        platform.initError = StateError('already initialized');
        expect(await webAuth('a@b.c').attemptSilentAuth(), isFalse);
        expect(GoogleSignInAuthenticator.pageClientId, clientId);
      },
    );

    test('an installed app records none (#4167)', () async {
      platform.lightweightResult = FakeGoogleSignInPlatform.resultsFor('a@b.c');
      expect(await GoogleSignInAuthenticator().attemptSilentAuth(), isTrue);
      expect(GoogleSignInAuthenticator.pageClientId, isNull);
    });

    test(
      'with no client id the sign-in fails before the SDK is touched',
      () async {
        final web = GoogleSignInAuthenticator(
          isWeb: true,
          webClientId: () async => null,
        );
        await expectLater(
          web.authenticate(),
          throwsA(
            isA<CloudStorageException>().having(
              (e) => e.toString(),
              'message',
              contains('client id'),
            ),
          ),
        );
        expect(platform.initCalls, isEmpty);
        expect(await web.attemptSilentAuth(), isFalse);
      },
    );

    test('signs in through the client authorization, since the web plugin '
        'has no authenticate, and names the account from Drive', () async {
      platform.webPlugin = true;
      final web = webAuth('diver@example.com');
      await web.authenticate();
      expect(platform.promptedAuthorizations, 1);
      expect(platform.lightweightCalls, 0);
      expect(web.authClient, isA<TimeoutHttpClient>());
      expect(await web.userEmail, 'diver@example.com');
    });

    test('a tap during the silent sign-in shares its initialization', () async {
      platform.webPlugin = true;
      final gate = platform.initGate = Completer<void>();
      final web = webAuth('diver@example.com');
      final silent = web.attemptSilentAuth();
      final tapped = web.authenticate();
      await pumpEventQueue();
      gate.complete();
      expect(await silent, isTrue);
      await tapped;
      expect(platform.initCalls, hasLength(1));
      expect(web.authClient, isNotNull);
    });

    test('a failed initialization is tried again', () async {
      platform.webPlugin = true;
      platform.initError = const GoogleScriptNotLoaded();
      final web = webAuth('diver@example.com');
      await expectLater(
        web.authenticate(),
        throwsA(isA<CloudStorageException>()),
      );
      platform.initError = null;
      await web.authenticate();
      expect(platform.initCalls, hasLength(2));
      expect(await web.userEmail, 'diver@example.com');
    });

    Matcher shows(Object message) => throwsA(
      isA<CloudStorageException>().having(
        (e) => e.displayMessage,
        'displayMessage',
        message,
      ),
    );

    test('a script that does not load says so', () async {
      platform.webPlugin = true;
      platform.initError = const GoogleScriptNotLoaded();
      await expectLater(
        webAuth('diver@example.com').authenticate(),
        shows(googleScriptNotLoaded),
      );
    });

    const popupBlocked = GoogleSignInException(
      code: GoogleSignInExceptionCode.uiUnavailable,
      description: 'popup_failed_to_open',
    );

    test('a blocked popup says so', () async {
      platform.webPlugin = true;
      platform.promptError = popupBlocked;
      await expectLater(
        webAuth('diver@example.com').authenticate(),
        shows(googlePopupBlocked),
      );
    });

    test('outside a browser the same code keeps its wording', () async {
      platform.authenticateError = popupBlocked;
      await expectLater(
        GoogleSignInAuthenticator().authenticate(),
        shows(startsWith('Google Sign-In failed')),
      );
    });

    test('another account is refused in a browser too', () async {
      platform.webPlugin = true;
      final web = webAuth('other@example.com');
      await expectLater(
        web.authenticate(expectedAccount: 'diver@example.com'),
        throwsA(
          isA<CloudAccountMismatchException>().having(
            (e) => e.signedInAs,
            'signedInAs',
            'other@example.com',
          ),
        ),
      );
      expect(platform.signOutCalls, 1);
      expect(web.authClient, isNull);
      expect(await web.userEmail, isNull);
    });

    test('a rejected token is renewed from the authorization Google still '
        'holds, without One Tap', () async {
      platform.webPlugin = true;
      final web = webAuth('diver@example.com');
      await web.authenticate();
      await web.handleAuthFailure();
      expect(web.authClient, isNull);
      expect(await web.attemptSilentAuth(), isTrue);
      expect(platform.lightweightCalls, 0);
      expect(platform.authorizationCalls, 1);
      expect(web.authClient, isNotNull);
      expect(await web.userEmail, 'diver@example.com');
    });

    test('with nothing granted the browser needs a sign-in', () async {
      platform.webPlugin = true;
      platform.scopeGranted = false;
      final web = webAuth('diver@example.com');
      expect(await web.attemptSilentAuth(), isFalse);
      expect(web.lastSilentAuthThrew, isFalse);
      expect(platform.authorizationCalls, 1);
      expect(platform.lightweightCalls, 0);
    });

    test(
      'a renewal whose account read fails closes the client it built',
      () async {
        platform.webPlugin = true;
        final transport = _ClosingClient(
          MockClient((request) async => throw http.ClientException('offline')),
        );
        final web = GoogleSignInAuthenticator(
          isWeb: true,
          webClientId: () async => clientId,
          baseClient: () => transport,
        );
        expect(await web.attemptSilentAuth(), isFalse);
        expect(web.lastSilentAuthThrew, isTrue);
        expect(web.authClient, isNull);
        expect(transport.closed, isTrue);
      },
    );
  });
}

/// A transport that records whether the authenticator closed it.
class _ClosingClient extends http.BaseClient {
  _ClosingClient(this._inner);

  final http.Client _inner;
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);

  @override
  void close() {
    closed = true;
    _inner.close();
  }
}
