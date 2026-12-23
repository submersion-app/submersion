import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
// The app-facing google_sign_in package is driven indirectly here: the
// authenticator talks to GoogleSignIn.instance, which delegates to whatever
// GoogleSignInPlatform.instance is set to. Only the platform interface needs
// importing (it re-exports the exception and result types used below).
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_drive_errors.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_sign_in_authenticator.dart';
import 'package:submersion/core/services/cloud_storage/http_timeouts.dart';
import 'package:submersion_google_sign_in_web/deferred_google_sign_in.dart';

/// Drives [GoogleSignInAuthenticator] through a fake [GoogleSignInPlatform]
/// rather than the real plugin, so the mobile/macOS auth path is exercisable
/// off-device. MockPlatformInterfaceMixin bypasses the platform-interface
/// token check that would otherwise reject a non-official implementation.
class _FakePlatform extends GoogleSignInPlatform
    with MockPlatformInterfaceMixin {
  final List<InitParameters> initCalls = [];
  int signOutCalls = 0;

  /// Result for attemptLightweightAuthentication; null means "no cached
  /// session", which is what a never-signed-in user looks like.
  AuthenticationResults? lightweightResult;

  /// Result for an explicit authenticate(); when null, [authenticateError] is
  /// thrown instead.
  AuthenticationResults? authenticateResult;
  Object? authenticateError;

  /// Token returned for scope authorization; null means "not authorized".
  ClientAuthorizationTokenData? authorizationToken =
      const ClientAuthorizationTokenData(accessToken: 'access-token-1');

  static AuthenticationResults resultsFor(String email) =>
      AuthenticationResults(
        user: GoogleSignInUserData(email: email, id: 'id-$email'),
        authenticationTokens: const AuthenticationTokenData(
          idToken: 'id-token',
        ),
      );

  /// When set, init does not finish until this completes, as in a browser
  /// still loading Google's script.
  Completer<void>? initGate;

  /// When set, init throws this after counting the call.
  Object? initError;

  @override
  Future<void> init(InitParameters params) async {
    initCalls.add(params);
    await initGate?.future;
    final error = initError;
    if (error != null) throw error;
  }

  /// How many times lightweight authentication ran. On Android it goes
  /// through Credential Manager, which needs a foreground activity, so a
  /// token refresh must not depend on it.
  int lightweightCalls = 0;

  /// Mirrors google_sign_in_web 1.1.3: supportsAuthenticate() is false,
  /// authenticate() throws, and the lightweight sign-in only starts One
  /// Tap and answers null rather than a future.
  bool webPlugin = false;

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) {
    lightweightCalls++;
    if (webPlugin) return null;
    return Future.value(lightweightResult);
  }

  /// Access tokens handed to clearAuthorizationToken, in call order.
  final List<String> clearedTokens = [];

  /// When set, clearAuthorizationToken throws this instead of recording.
  Object? clearTokenError;

  /// When set, clearAuthorizationToken does not finish until this completes,
  /// holding the eviction open the way a slow platform call does.
  Completer<void>? clearGate;

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async {
    await clearGate?.future;
    final error = clearTokenError;
    if (error != null) throw error;
    clearedTokens.add(params.accessToken);
  }

  @override
  bool supportsAuthenticate() => !webPlugin;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    if (webPlugin) {
      throw UnimplementedError(
        'authenticate is not supported on the web. '
        'Instead, use renderButton to create a sign-in widget.',
      );
    }
    final error = authenticateError;
    if (error != null) throw error;
    return authenticateResult!;
  }

  @override
  bool authorizationRequiresUserInteraction() => false;

  /// How many times a scope authorization was requested without a prompt.
  /// One per installed client, so it counts clients without reaching into the
  /// authenticator.
  int authorizationCalls = 0;

  /// Whether the account's grant really includes the requested scope. Mirrors
  /// the iOS and macOS plugin: only the non-prompting path checks the granted
  /// scopes, and the prompting path returns whatever token consent produced.
  bool scopeGranted = true;

  /// How many times a scope authorization was requested with a prompt: the
  /// browser's sign-in, where the web plugin has no authenticate().
  int promptedAuthorizations = 0;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    if (params.request.promptIfUnauthorized) {
      promptedAuthorizations++;
      final error = promptError;
      if (error != null) throw error;
      return authorizationToken;
    }
    authorizationCalls++;
    final error = authorizationError;
    if (error != null) throw error;
    return scopeGranted ? authorizationToken : null;
  }

  /// When set, an authorization with a prompt throws, as it does when the
  /// browser blocks Google's popup.
  Object? promptError;

  /// When set, a scope authorization throws, as it does with no network.
  Object? authorizationError;

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;

  /// When set, signOut throws this after counting the call.
  Object? signOutError;

  @override
  Future<void> signOut(SignOutParams params) async {
    signOutCalls++;
    final error = signOutError;
    if (error != null) throw error;
  }

  @override
  Future<void> disconnect(DisconnectParams params) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePlatform platform;
  late GoogleSignInAuthenticator auth;
  late GoogleSignInPlatform originalPlatform;

  setUp(() {
    platform = _FakePlatform();
    originalPlatform = GoogleSignInPlatform.instance;
    GoogleSignInPlatform.instance = platform;
    auth = GoogleSignInAuthenticator();
  });

  tearDown(() => GoogleSignInPlatform.instance = originalPlatform);

  group('attemptSilentAuth', () {
    test('succeeds in a fresh process with no authenticate() call', () async {
      // Cold-launch regression guard, and the reason this authenticator has no
      // in-process opt-in flag: sync calls isAuthenticated() first thing after
      // a restart. A flag defaulting to false here would report every launch
      // as unauthenticated (manual checklist item 2).
      platform.lightweightResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );

      expect(await auth.attemptSilentAuth(), isTrue);
      expect(auth.authClient, isNotNull);
      expect(await auth.userEmail, 'diver@example.com');
    });

    test('installs a client with request deadlines', () async {
      // google_sign_in builds the authorized client itself, over a transport
      // this app never sees, so the deadlines have to go on the outside. A
      // bare client parked a wedged Drive request forever -- on sync and, via
      // mediaHttpClient(), on the media transfer queue (#1279).
      platform.lightweightResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );

      expect(await auth.attemptSilentAuth(), isTrue);
      expect(auth.authClient, isA<TimeoutHttpClient>());
    });

    test('returns false when there is no cached session', () async {
      platform.lightweightResult = null;

      expect(await auth.attemptSilentAuth(), isFalse);
      expect(auth.authClient, isNull);
    });

    test('returns false when the scope is not authorized', () async {
      platform.lightweightResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );
      platform.authorizationToken = null;

      expect(await auth.attemptSilentAuth(), isFalse);
      expect(auth.authClient, isNull);
    });

    test('reuses the installed client without re-querying', () async {
      platform.lightweightResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );
      expect(await auth.attemptSilentAuth(), isTrue);
      final first = auth.authClient;

      platform.lightweightResult = null; // would fail if consulted again
      expect(await auth.attemptSilentAuth(), isTrue);
      expect(auth.authClient, same(first));
    });

    test(
      'two concurrent callers authorize once and install one client',
      () async {
        // The reuse guard above is read BEFORE the SDK round trip, so without
        // single-flighting both callers install and the second _installClient
        // closes the client the first already handed to the provider and to the
        // media store. Nothing rebuilds from a still-non-null authClient, so
        // every later Drive call fails with "Client is already closed" for the
        // rest of the process.
        platform.lightweightResult = _FakePlatform.resultsFor(
          'diver@example.com',
        );

        final results = await Future.wait([
          auth.attemptSilentAuth(),
          auth.attemptSilentAuth(),
        ]);

        expect(results, [true, true]);
        expect(platform.authorizationCalls, 1);
        expect(auth.authClient, isNotNull);
      },
    );

    test('swallows platform errors and reports failure', () async {
      GoogleSignInPlatform.instance = _ThrowingInitPlatform();
      final failing = GoogleSignInAuthenticator();

      expect(await failing.attemptSilentAuth(), isFalse);
    });
  });

  test(
    'a silent sign-in that throws says so, unlike having no grant',
    () async {
      platform
        ..lightweightResult = _FakePlatform.resultsFor('diver@example.com')
        ..authorizationError = Exception('no network');

      expect(await auth.attemptSilentAuth(), isFalse);
      expect(auth.lastSilentAuthThrew, isTrue);

      platform
        ..authorizationError = null
        ..authorizationToken = null;

      expect(await auth.attemptSilentAuth(), isFalse);
      expect(auth.lastSilentAuthThrew, isFalse);
    },
  );

  group('a sign-in expected to be a particular account (#3811)', () {
    setUp(() {
      platform.authenticateResult = _FakePlatform.resultsFor(
        'other@example.com',
      );
    });

    test('another account is refused, not reported as a failure', () async {
      await expectLater(
        auth.authenticate(expectedAccount: 'diver@example.com'),
        throwsA(
          isA<CloudAccountMismatchException>().having(
            (e) => e.signedInAs,
            'signedInAs',
            'other@example.com',
          ),
        ),
      );
      expect(auth.authClient, isNull);
      expect(platform.authorizationCalls, 0);
    });

    test('the SDK forgets it, so a cold launch cannot return it', () async {
      await expectLater(
        auth.authenticate(expectedAccount: 'diver@example.com'),
        throwsA(isA<CloudAccountMismatchException>()),
      );
      expect(platform.signOutCalls, 1);
    });

    test('a failed SDK sign-out does not change the outcome', () async {
      platform.signOutError = Exception('plugin down');

      await expectLater(
        auth.authenticate(expectedAccount: 'diver@example.com'),
        throwsA(isA<CloudAccountMismatchException>()),
      );
    });

    test('the session already here survives', () async {
      platform.authenticateResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );
      await auth.authenticate();
      final client = auth.authClient;
      platform.authenticateResult = _FakePlatform.resultsFor(
        'other@example.com',
      );

      await expectLater(
        auth.authenticate(expectedAccount: 'diver@example.com'),
        throwsA(isA<CloudAccountMismatchException>()),
      );

      expect(identical(auth.authClient, client), isTrue);
      expect(await auth.userEmail, 'diver@example.com');
    });

    test('the same account signs in', () async {
      await auth.authenticate(expectedAccount: 'Other@Example.com');

      expect(auth.authClient, isNotNull);
      expect(platform.signOutCalls, 0);
    });
  });

  group('authenticate', () {
    test('installs a client and exposes the account email', () async {
      platform.authenticateResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );

      await auth.authenticate();

      expect(auth.authClient, isNotNull);
      expect(await auth.userEmail, 'diver@example.com');
    });

    test('refuses a consent that left the Drive box unticked', () async {
      // Google's consent page gives Drive a checkbox of its own, and the
      // sign-in still succeeds without it. Installing that token left the
      // account reading as signed in while every Drive call failed with
      // insufficient_scope (#3835).
      platform.authenticateResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );
      platform.scopeGranted = false;

      await expectLater(
        auth.authenticate(),
        throwsA(
          isA<CloudStorageException>()
              .having((e) => e.message, 'message', contains('Google Drive box'))
              .having((e) => e.cause, 'cause', isNull),
        ),
      );

      expect(auth.authClient, isNull);
      expect(await auth.userEmail, isNull);
    });

    test('maps user cancellation to a CloudStorageException', () async {
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );

      await expectLater(
        auth.authenticate(),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('cancelled'),
          ),
        ),
      );
    });

    test('does not call a Play services refusal a user cancellation', () async {
      // google_sign_in reports a Google Play services refusal under the
      // same `canceled` code as a real dismissal. Users on a build whose
      // signing certificate has no registered Android OAuth client hit this
      // on every attempt, and the old wording told them they had cancelled
      // a dialog they never saw. See scripts/checks/check_apk_signing_cert.py.
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: '[16] Account reauth failed.',
      );

      await expectLater(
        auth.authenticate(),
        throwsA(
          isA<CloudStorageException>()
              .having((e) => e.message, 'message', isNot(contains('cancelled')))
              .having(
                (e) => e.displayMessage,
                'displayMessage',
                contains('Account reauth failed'),
              ),
        ),
      );
    });

    test('a refusal shows the status once, with no plugin internals', () async {
      // displayMessage appends the cause, and the Cloud Sync snackbar renders
      // displayMessage. Passing the GoogleSignInException itself as the cause
      // therefore put its toString -- including the word "canceled" -- back on
      // screen, and repeated the status the message already carried.
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: '[16] Account reauth failed.',
      );

      await expectLater(
        auth.authenticate(),
        throwsA(
          isA<CloudStorageException>()
              .having(
                (e) => e.displayMessage,
                'displayMessage',
                isNot(contains('GoogleSignInException')),
              )
              .having(
                (e) => e.displayMessage.toLowerCase(),
                'displayMessage',
                isNot(contains('cancel')),
              )
              .having(
                (e) => '[16]'.allMatches(e.displayMessage).length,
                'occurrences of the status',
                1,
              ),
        ),
      );
    });

    test('a dismissal shows no plugin internals either', () async {
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'activity is cancelled by the user.',
      );

      await expectLater(
        auth.authenticate(),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.displayMessage,
            'displayMessage',
            isNot(contains('GoogleSignInException')),
          ),
        ),
      );
    });

    test('still treats a dismissed sign-in dialog as a cancellation', () async {
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'activity is cancelled by the user.',
      );

      await expectLater(
        auth.authenticate(),
        throwsA(
          isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('cancelled'),
          ),
        ),
      );
    });

    test('maps other sign-in failures with their description', () async {
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'network unreachable',
      );

      await expectLater(
        auth.authenticate(),
        throwsA(
          isA<CloudStorageException>()
              .having(
                (e) => e.displayMessage,
                'displayMessage',
                contains('network unreachable'),
              )
              .having(
                (e) => e.displayMessage,
                'displayMessage',
                isNot(contains('GoogleSignInException')),
              ),
        ),
      );
    });

    test('wraps a non-GoogleSignInException failure', () async {
      platform.authenticateError = StateError('boom');

      await expectLater(
        auth.authenticate(),
        throwsA(isA<CloudStorageException>()),
      );
    });
  });

  group('session teardown', () {
    setUp(() async {
      platform.authenticateResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );
      await auth.authenticate();
    });

    test('signOut clears the client and the account', () async {
      await auth.signOut();

      expect(platform.signOutCalls, 1);
      expect(auth.authClient, isNull);
      expect(await auth.userEmail, isNull);
    });

    test('handleAuthFailure drops the client but keeps the account', () async {
      // Deliberate asymmetry with the desktop authenticator: a transient token
      // refresh must not blank a still-valid account. The stale address is
      // suppressed at the UI layer by googleDriveAccountEmailProvider, which
      // gates on the auth flag.
      await auth.handleAuthFailure();

      expect(auth.authClient, isNull);
      expect(await auth.userEmail, 'diver@example.com');
    });

    test(
      'handleAuthFailure clears the rejected token from the cache',
      () async {
        // The SDK caches access tokens and can hand back one the API has
        // already rejected. Without clearing it, the retry after a 401 got the
        // same dead token and failed the same way on every sync (#3602).
        await auth.handleAuthFailure();

        expect(platform.clearedTokens, ['access-token-1']);
      },
    );

    test('handleAuthFailure survives a failure to clear the token', () async {
      platform.clearTokenError = StateError('clear failed');

      await auth.handleAuthFailure();

      expect(auth.authClient, isNull);
    });

    test(
      'a token refresh reuses the known account without signing in',
      () async {
        // An expired access token is refreshed by asking for the account's
        // authorization again. Lightweight sign-in is not needed for that and
        // must not be used: on Android it needs a foreground activity, so a
        // background sync could never refresh, and the diver had to sign in by
        // hand every time the hourly token expired (#3602).
        await auth.handleAuthFailure();
        platform.lightweightResult = null; // would fail if consulted
        platform.authorizationToken = const ClientAuthorizationTokenData(
          accessToken: 'access-token-2',
        );

        expect(await auth.attemptSilentAuth(), isTrue);
        expect(auth.authClient, isNotNull);
        expect(platform.lightweightCalls, 0);
        expect(await auth.userEmail, 'diver@example.com');

        // The new token is the one cleared on the next rejection.
        await auth.handleAuthFailure();
        expect(platform.clearedTokens, ['access-token-1', 'access-token-2']);
      },
    );

    test('a re-auth waits until the rejected token is evicted', () async {
      // Any caller may ask for auth while the eviction is still running (the
      // Cloud Sync page's unawaited refreshState, the media store's supplier).
      // Authorizing in that window got the dead token back from the SDK
      // cache and installed it, so the retry failed on it again.
      final gate = Completer<void>();
      platform.clearGate = gate;
      final callsBefore = platform.authorizationCalls;

      final failure = auth.handleAuthFailure();
      final reauth = auth.attemptSilentAuth();
      await pumpEventQueue();
      expect(platform.authorizationCalls, callsBefore);

      gate.complete();
      await failure;
      expect(await reauth, isTrue);
      expect(platform.authorizationCalls, callsBefore + 1);
    });

    test('a token refresh fails when the scope was revoked', () async {
      await auth.handleAuthFailure();
      platform.authorizationToken = null;

      expect(await auth.attemptSilentAuth(), isFalse);
      expect(auth.authClient, isNull);
    });

    test('a signed-out authenticator can silently sign in again', () async {
      await auth.signOut();
      platform.lightweightResult = _FakePlatform.resultsFor(
        'diver@example.com',
      );

      expect(await auth.attemptSilentAuth(), isTrue);
    });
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
        auth.authenticate(),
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

/// Platform whose init() throws, to exercise attemptSilentAuth's catch.
class _ThrowingInitPlatform extends _FakePlatform {
  @override
  Future<void> init(InitParameters params) async =>
      throw StateError('init failed');
}
