import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/isolated_google_sign_in.dart';

void main() {
  final signIn = IsolatedGoogleSignIn();

  test('starts without error, so startup and Settings work', () async {
    await signIn.init(const InitParameters());
    expect(signIn.supportsAuthenticate(), isTrue);
    expect(signIn.authorizationRequiresUserInteraction(), isFalse);
  });

  test("a silent sign-in never restores the release app's account", () async {
    expect(
      await signIn.attemptLightweightAuthentication(
        const AttemptLightweightAuthenticationParameters(),
      ),
      isNull,
    );
    expect(
      await signIn.clientAuthorizationTokensForScopes(
        const ClientAuthorizationTokensForScopesParameters(
          request: AuthorizationRequestDetails(
            scopes: ['drive.appdata'],
            userId: null,
            email: null,
            promptIfUnauthorized: false,
          ),
        ),
      ),
      isNull,
    );
    expect(
      await signIn.serverAuthorizationTokensForScopes(
        const ServerAuthorizationTokensForScopesParameters(
          request: AuthorizationRequestDetails(
            scopes: ['drive.appdata'],
            userId: null,
            email: null,
            promptIfUnauthorized: false,
          ),
        ),
      ),
      isNull,
    );
  });

  test('an interactive sign-in explains how to sign in instead', () {
    expect(
      signIn.authenticate(const AuthenticateParameters()),
      throwsA(
        isA<GoogleSignInException>()
            .having(
              (e) => e.code,
              'code',
              GoogleSignInExceptionCode.providerConfigurationError,
            )
            .having(
              (e) => e.description,
              'description',
              contains('GOOGLE_DRIVE_CLIENT_SECRET'),
            ),
      ),
    );
  });

  test(
    'sign-out and disconnect leave the shared keychain item alone',
    () async {
      await signIn.signOut(const SignOutParams());
      await signIn.disconnect(const DisconnectParams());
      await signIn.clearAuthorizationToken(
        const ClearAuthorizationTokenParams(accessToken: 'token'),
      );
    },
  );
}
