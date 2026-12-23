import 'dart:async';

import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

/// Google's sign-in script did not load in time: the network is down or slow,
/// or something in the browser blocks it. Its loader reports neither.
class GoogleScriptNotLoaded implements Exception {
  const GoogleScriptNotLoaded();

  @override
  String toString() => 'GoogleScriptNotLoaded';
}

/// Starts loading Google's sign-in script ahead of a sign-in, where a browser
/// needs one. Does nothing on any other platform.
void warmUpGoogleSignIn() {
  if (GoogleSignInPlatform.instance case final DeferredGoogleSignIn signIn) {
    signIn.warmUp();
  }
}

/// Stands in for google_sign_in_web's plugin, whose constructor loads
/// Google's script, and creates it only once sign-in is used (issue #4168).
class DeferredGoogleSignIn extends GoogleSignInPlatform {
  DeferredGoogleSignIn({
    required GoogleSignInPlatform Function() create,
    Duration loadLimit = const Duration(seconds: 20),
  }) : _create = create,
       _loadLimit = loadLimit;

  final GoogleSignInPlatform Function() _create;
  final Duration _loadLimit;

  /// The real plugin, once something has asked for the script.
  GoogleSignInPlatform? _plugin;

  /// The first [init] while it waits for the script.
  Future<void>? _starting;

  bool _ready = false;

  /// Starts loading the script. Never throws: the sign-in that follows tries
  /// again, and reports it.
  void warmUp() {
    try {
      _plugin ??= _create();
    } catch (_) {
      // Left for init to report.
    }
  }

  @override
  Future<void> init(InitParameters params) {
    final plugin = _plugin ??= _create();
    // The plugin accepts one init, and says so itself.
    if (_ready || _starting != null) return plugin.init(params);
    return _starting = _start(
      plugin,
      params,
    ).whenComplete(() => _starting = null);
  }

  Future<void> _start(
    GoogleSignInPlatform plugin,
    InitParameters params,
  ) async {
    try {
      await plugin
          .init(params)
          .timeout(
            _loadLimit,
            onTimeout: () => throw const GoogleScriptNotLoaded(),
          );
      _ready = true;
    } catch (_) {
      // A plugin loads the script once and accepts one init, so another try
      // needs a new one.
      _plugin = null;
      rethrow;
    }
  }

  /// The plugin after a successful [init]. Before one, the real plugin's calls
  /// would wait forever.
  GoogleSignInPlatform get _session {
    final plugin = _plugin;
    if (!_ready || plugin == null) {
      throw StateError('Google sign-in has not been initialized');
    }
    return plugin;
  }

  /// [_session] once a running [init] is over, or null when there is none:
  /// then this page holds nothing of Google's to clear.
  Future<GoogleSignInPlatform?> _sessionIfAny() async {
    try {
      await _starting;
    } catch (_) {
      // Reported to whoever called init.
    }
    return _ready ? _plugin : null;
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) => _session.attemptLightweightAuthentication(params);

  // These two answer as google_sign_in_web does, without needing it.
  @override
  bool supportsAuthenticate() => false;

  @override
  bool authorizationRequiresUserInteraction() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async => _session.authenticate(params);

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async => _session.clientAuthorizationTokensForScopes(params);

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => _session.serverAuthorizationTokensForScopes(params);

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async => (await _sessionIfAny())?.clearAuthorizationToken(params);

  @override
  Future<void> signOut(SignOutParams params) async =>
      (await _sessionIfAny())?.signOut(params);

  @override
  Future<void> disconnect(DisconnectParams params) async =>
      _session.disconnect(params);

  @override
  Stream<AuthenticationEvent> get authenticationEvents =>
      (_ready ? _plugin?.authenticationEvents : null) ?? const Stream.empty();
}
