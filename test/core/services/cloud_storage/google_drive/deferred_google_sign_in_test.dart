import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:submersion_google_sign_in_web/deferred_google_sign_in.dart';

/// Stands for google_sign_in_web's plugin: creating one is what loads
/// Google's script, and its init() finishes once the script is there.
class _Plugin extends GoogleSignInPlatform {
  _Plugin({bool loaded = true}) {
    if (loaded) script.complete();
  }

  final script = Completer<void>();
  final calls = <String>[];
  final events = StreamController<AuthenticationEvent>.broadcast();

  @override
  Future<void> init(InitParameters params) {
    calls.add('init ${params.clientId}');
    return script.future;
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) {
    calls.add('lightweight');
    return null;
  }

  @override
  bool supportsAuthenticate() => false;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) {
    calls.add('authenticate');
    throw UnimplementedError('use renderButton');
  }

  @override
  bool authorizationRequiresUserInteraction() => true;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    calls.add('client ${params.request.scopes.single}');
    return const ClientAuthorizationTokenData(accessToken: 'token');
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async {
    calls.add('server ${params.request.scopes.single}');
    return const ServerAuthorizationTokenData(serverAuthCode: 'code');
  }

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async => calls.add('clear ${params.accessToken}');

  @override
  Future<void> signOut(SignOutParams params) async => calls.add('signOut');

  @override
  Future<void> disconnect(DisconnectParams params) async =>
      calls.add('disconnect');

  @override
  Stream<AuthenticationEvent> get authenticationEvents => events.stream;
}

/// Issue #4168: a visit that does not use Google Drive must not load
/// Google's sign-in script.
void main() {
  const params = InitParameters(clientId: 'id');
  const request = AuthorizationRequestDetails(
    scopes: ['drive'],
    userId: null,
    email: null,
    promptIfUnauthorized: true,
  );
  const clear = ClearAuthorizationTokenParams(accessToken: 'token');

  /// A stand-in whose plugins are [plugins], in order, and the ones it has
  /// created so far.
  ({DeferredGoogleSignIn signIn, List<_Plugin> created}) standIn(
    List<_Plugin> plugins,
  ) {
    final created = <_Plugin>[];
    final signIn = DeferredGoogleSignIn(
      create: () {
        final plugin = plugins[created.length];
        created.add(plugin);
        return plugin;
      },
    );
    return (signIn: signIn, created: created);
  }

  test('nothing is created until sign-in is used', () {
    final (:signIn, :created) = standIn([_Plugin()]);
    expect(signIn.supportsAuthenticate(), isFalse);
    expect(signIn.authorizationRequiresUserInteraction(), isTrue);
    expect(created, isEmpty);
  });

  test('warm-up and init share one plugin', () async {
    final (:signIn, :created) = standIn([_Plugin()]);
    signIn.warmUp();
    signIn.warmUp();
    expect(created, hasLength(1));
    await signIn.init(params);
    expect(created.single.calls, ['init id']);
  });

  test('a warm-up that cannot create the plugin stays quiet, and init tries '
      'again', () async {
    var attempts = 0;
    final plugin = _Plugin();
    final signIn = DeferredGoogleSignIn(
      create: () => ++attempts == 1 ? throw StateError('blocked') : plugin,
    );
    signIn.warmUp();
    await signIn.init(params);
    expect(attempts, 2);
    expect(plugin.calls, ['init id']);
  });

  test('a script that never loads fails after 20 seconds, and the next init '
      'starts afresh', () {
    fakeAsync((async) {
      final (:signIn, :created) = standIn([_Plugin(loaded: false), _Plugin()]);
      Object? error;
      signIn.init(params).catchError((Object e) => error = e);
      async.elapse(const Duration(seconds: 19));
      expect(error, isNull);
      async.elapse(const Duration(seconds: 1));
      expect(error, isA<GoogleScriptNotLoaded>());

      var ready = false;
      signIn.init(params).then((_) => ready = true);
      async.flushMicrotasks();
      expect(ready, isTrue);
      expect(created, hasLength(2));

      signIn.signOut(const SignOutParams());
      async.flushMicrotasks();
      expect(created.last.calls, ['init id', 'signOut']);
      expect(created.first.calls, ['init id']);
    });
  });

  test('a warm-up whose script died is replaced in the same init', () {
    fakeAsync((async) {
      final (:signIn, :created) = standIn([_Plugin(loaded: false), _Plugin()]);
      signIn.warmUp();
      async.elapse(const Duration(minutes: 1));

      var ready = false;
      signIn.init(params).then((_) => ready = true);
      async.elapse(const Duration(seconds: 1));
      expect(ready, isTrue);
      expect(created, hasLength(2));
      expect(created.last.calls, ['init id']);
    });
  });

  test('a warm-up that loaded long ago is used as it is', () {
    fakeAsync((async) {
      final (:signIn, :created) = standIn([_Plugin()]);
      signIn.warmUp();
      async.elapse(const Duration(minutes: 1));

      var ready = false;
      signIn.init(params).then((_) => ready = true);
      async.elapse(const Duration(minutes: 1));
      expect(ready, isTrue);
      expect(created.single.calls, ['init id']);
    });
  });

  test('a warm-up still within its time is waited for', () {
    fakeAsync((async) {
      final (:signIn, :created) = standIn([_Plugin(loaded: false)]);
      signIn.warmUp();
      async.elapse(const Duration(seconds: 5));

      var ready = false;
      signIn.init(params).then((_) => ready = true);
      async.elapse(const Duration(seconds: 10));
      created.single.script.complete();
      async.flushMicrotasks();
      expect(ready, isTrue);
      expect(created, hasLength(1));
    });
  });

  test('signing out before any sign-in does nothing', () async {
    final (:signIn, :created) = standIn([_Plugin()]);
    await signIn.signOut(const SignOutParams());
    await signIn.clearAuthorizationToken(clear);
    expect(created, isEmpty);

    signIn.warmUp();
    await signIn.signOut(const SignOutParams());
    await signIn.clearAuthorizationToken(clear);
    expect(created.single.calls, isEmpty);
  });

  test('signing out while the script loads waits for it', () async {
    final (:signIn, :created) = standIn([_Plugin(loaded: false)]);
    final init = signIn.init(params);
    final signOut = signIn.signOut(const SignOutParams());
    await pumpEventQueue();
    expect(created.single.calls, ['init id']);
    created.single.script.complete();
    await init;
    await signOut;
    expect(created.single.calls, ['init id', 'signOut']);
  });

  test('signing out finishes when the script it waits for never loads', () {
    fakeAsync((async) {
      final (:signIn, :created) = standIn([_Plugin(loaded: false)]);
      signIn.init(params).ignore();
      var done = false;
      signIn.signOut(const SignOutParams()).then((_) => done = true);
      async.elapse(const Duration(seconds: 20));
      expect(done, isTrue);
      expect(created.single.calls, ['init id']);
    });
  });

  test('calls that need a session throw before init', () async {
    final (:signIn, :created) = standIn([_Plugin()]);
    final needsInit = throwsA(isA<StateError>());
    await expectLater(
      signIn.clientAuthorizationTokensForScopes(
        const ClientAuthorizationTokensForScopesParameters(request: request),
      ),
      needsInit,
    );
    await expectLater(
      signIn.serverAuthorizationTokensForScopes(
        const ServerAuthorizationTokensForScopesParameters(request: request),
      ),
      needsInit,
    );
    await expectLater(signIn.disconnect(const DisconnectParams()), needsInit);
    expect(await signIn.authenticationEvents.isEmpty, isTrue);
    expect(created, isEmpty);
  });

  test('after init every call reaches the plugin', () async {
    final (:signIn, :created) = standIn([_Plugin()]);
    await signIn.init(params);
    final plugin = created.single;

    final client = await signIn.clientAuthorizationTokensForScopes(
      const ClientAuthorizationTokensForScopesParameters(request: request),
    );
    final server = await signIn.serverAuthorizationTokensForScopes(
      const ServerAuthorizationTokensForScopesParameters(request: request),
    );
    expect(client?.accessToken, 'token');
    expect(server?.serverAuthCode, 'code');
    expect(
      signIn.attemptLightweightAuthentication(
        const AttemptLightweightAuthenticationParameters(),
      ),
      isNull,
    );
    await expectLater(
      signIn.authenticate(const AuthenticateParameters()),
      throwsUnimplementedError,
    );
    await signIn.clearAuthorizationToken(clear);
    await signIn.signOut(const SignOutParams());
    await signIn.disconnect(const DisconnectParams());
    expect(plugin.calls, [
      'init id',
      'client drive',
      'server drive',
      'lightweight',
      'authenticate',
      'clear token',
      'signOut',
      'disconnect',
    ]);

    final event = signIn.authenticationEvents.first;
    plugin.events.add(AuthenticationEventSignOut());
    expect(await event, isA<AuthenticationEventSignOut>());
  });

  group('warmUpGoogleSignIn', () {
    test('warms up the stand-in the page registered', () {
      final original = GoogleSignInPlatform.instance;
      addTearDown(() => GoogleSignInPlatform.instance = original);
      final (:signIn, :created) = standIn([_Plugin()]);
      GoogleSignInPlatform.instance = signIn;
      warmUpGoogleSignIn();
      expect(created, hasLength(1));
    });

    test('leaves a native plugin alone', () {
      final original = GoogleSignInPlatform.instance;
      addTearDown(() => GoogleSignInPlatform.instance = original);
      final plugin = _Plugin();
      GoogleSignInPlatform.instance = plugin;
      warmUpGoogleSignIn();
      expect(plugin.calls, isEmpty);
    });
  });
}
