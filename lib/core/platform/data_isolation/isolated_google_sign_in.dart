import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

/// google_sign_in for an isolated run on macOS, where the SDK keeps the
/// signed-in account in one keychain item named by the bundle id. A dev
/// build shares that id with the release app, so the SDK would restore the
/// release app's account, and a sign-out or a new sign-in would replace it.
///
/// This stand-in never reaches the SDK: a silent sign-in finds no account,
/// sign-out has nothing to clear, and an interactive sign-in explains how to
/// sign in from a dev build instead. With `GOOGLE_DRIVE_CLIENT_SECRET`
/// defined, Drive uses the browser flow, whose tokens the prefixed secure
/// storage keeps apart, and never asks this class.
class IsolatedGoogleSignIn extends GoogleSignInPlatform {
  static const message =
      'Google sign-in is off in an isolated dev build on macOS: the account '
      'it stores is shared with the release app. Build with '
      '--dart-define=GOOGLE_DRIVE_CLIENT_SECRET=... to sign in through the '
      'browser instead.';

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async => null;

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async => throw const GoogleSignInException(
    code: GoogleSignInExceptionCode.providerConfigurationError,
    description: message,
  );

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async {}

  @override
  Future<void> signOut(SignOutParams params) async {}

  @override
  Future<void> disconnect(DisconnectParams params) async {}
}
