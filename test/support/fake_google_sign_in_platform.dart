import 'dart:async';

import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Stands in for the google_sign_in plugin, so GoogleSignInAuthenticator's
/// native and browser paths are exercisable off-device. MockPlatformInterfaceMixin bypasses the platform-interface
/// token check that would otherwise reject a non-official implementation.
class FakeGoogleSignInPlatform extends GoogleSignInPlatform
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
