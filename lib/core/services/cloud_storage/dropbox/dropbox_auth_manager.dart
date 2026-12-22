import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_api_client.dart'
    show DropboxAccount;
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_app.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_store.dart';
import 'package:submersion/core/services/cloud_storage/http_timeouts.dart';
import 'package:submersion/core/services/oauth/oauth_pkce.dart';
import 'package:submersion/core/services/logger_service.dart';

/// OAuth 2 PKCE lifecycle for Dropbox: authorize-URL construction, the
/// copy-paste code exchange, in-memory access-token caching with
/// single-flight refresh, and disconnect.
///
/// The refresh token is the only persisted credential (DropboxAuthStore);
/// access tokens (~4 h lifetime) live in memory only.
///
/// The transport carries [TimeoutHttpClient]'s deadlines: token refresh is
/// awaited inside DropboxApiClient's send loop, so a wedged refresh stalls
/// every Dropbox request behind it just as a wedged request would (#1279).
class DropboxAuthManager {
  DropboxAuthManager({
    this.appKey = dropboxAppKey,
    DropboxAuthStore? store,
    http.Client? httpClient,
    DateTime Function()? now,
    String Function()? verifierGenerator,
  }) : _store = store ?? DropboxAuthStore(),
       _http = httpClient ?? TimeoutHttpClient.overSockets(),
       _now = now ?? DateTime.now,
       _generateVerifier = verifierGenerator ?? generateCodeVerifier;

  static final _log = LoggerService.forClass(DropboxAuthManager);

  static final Uri _authorizeUri = Uri.parse(
    'https://www.dropbox.com/oauth2/authorize',
  );
  static final Uri _tokenUri = Uri.parse(
    'https://api.dropboxapi.com/oauth2/token',
  );
  static final Uri _revokeUri = Uri.parse(
    'https://api.dropboxapi.com/2/auth/token/revoke',
  );
  static final Uri _accountUri = Uri.parse(
    'https://api.dropboxapi.com/2/users/get_current_account',
  );

  /// Refresh slightly before Dropbox's expiry so an access token is never
  /// presented within its final minute.
  static const Duration _expiryMargin = Duration(seconds: 60);

  final String appKey;
  final DropboxAuthStore _store;
  final http.Client _http;
  final DateTime Function() _now;
  final String Function() _generateVerifier;

  /// The transport actually in use, so a test can assert that a manager
  /// nobody handed one to did not fall back to a deadline-free
  /// `http.Client()`.
  @visibleForTesting
  http.Client get transport => _http;

  String? _pendingVerifier;
  String? _accessToken;
  DateTime? _accessTokenExpiry;
  Future<String>? _refreshInFlight;

  /// Generates a fresh PKCE verifier and returns the authorize URL to open
  /// in the system browser. No redirect_uri: Dropbox then displays the
  /// authorization code for the user to copy into the app.
  Uri beginAuthorization() {
    if (appKey.isEmpty) {
      throw const CloudStorageException(
        'Dropbox is not configured in this build (missing app key).',
      );
    }
    final verifier = _generateVerifier();
    _pendingVerifier = verifier;
    return _authorizeUri.replace(
      queryParameters: {
        'client_id': appKey,
        'response_type': 'code',
        'code_challenge': codeChallengeS256(verifier),
        'code_challenge_method': 'S256',
        'token_access_type': 'offline',
      },
    );
  }

  /// Exchanges the pasted [code] for tokens, fetches the account labels,
  /// and persists the connection. Requires a preceding [beginAuthorization]
  /// in this session (the PKCE verifier is memory-only by design).
  ///
  /// With [expectedAccount] (an email) or [expectedAccountId] (a Dropbox
  /// `account_id`), another account throws [CloudAccountMismatchException]
  /// before anything is persisted. The id decides wherever both sides have
  /// one: several accounts can share an email, and an email can change while
  /// the account stays. With [expectedAccountId], an account whose id cannot
  /// be read (a failed lookup, or an answer without one) is refused too, as a
  /// [CloudStorageException]: it may be the very account the id is there to
  /// keep out. Without one, the email decides, and an unreadable account is
  /// not a refusal.
  Future<DropboxAuthData> completeAuthorization(
    String code, {
    String? expectedAccount,
    String? expectedAccountId,
  }) async {
    final verifier = _pendingVerifier;
    if (verifier == null) {
      throw const CloudStorageException(
        'No Dropbox authorization is in progress. Reopen the connect '
        'dialog and try again.',
      );
    }
    final tokens = await _requestToken({
      'code': code,
      'grant_type': 'authorization_code',
      'code_verifier': verifier,
      'client_id': appKey,
    });
    final refreshToken = tokens['refresh_token'];
    if (refreshToken is! String || refreshToken.isEmpty) {
      throw const CloudStorageException(
        'Dropbox did not return a refresh token.',
      );
    }

    var account = const DropboxAccount();
    try {
      account = await _fetchAccount(tokens['access_token'] as String);
    } catch (e) {
      // An account that cannot be read is not a refusal; the connection
      // itself succeeded, so no account-fetch failure of any kind may abort
      // the connect.
      _log.warning('Could not fetch Dropbox account info: $e');
    }

    final signedInAs = account.email ?? account.displayName;
    final idExpected = expectedAccountId?.trim().isNotEmpty ?? false;
    if (idExpected && account.accountId == null) {
      // The verifier stays: the dialog keeps the same authorize page open and
      // asks for another try, as it does after a failed token exchange.
      await _revokeRefused(tokens['access_token'] as String);
      throw const CloudStorageException(
        'Could not confirm which Dropbox account this is, so nothing was '
        'changed. Try connecting again.',
      );
    }
    if (!_isExpectedAccount(account, expectedAccount, expectedAccountId)) {
      _pendingVerifier = null;
      await _revokeRefused(tokens['access_token'] as String);
      throw CloudAccountMismatchException(_mismatchLabel(account, signedInAs));
    }

    final auth = DropboxAuthData(
      refreshToken: refreshToken,
      email: account.email,
      displayName: account.displayName,
      accountId: account.accountId,
    );
    await _store.save(auth);
    _pendingVerifier = null;
    _cacheAccessToken(tokens);
    _log.info('Dropbox connected');
    return auth;
  }

  /// Whether [account] is the one the sign-in had to be. By id where both
  /// sides have one, else by email (an empty side matches, as
  /// [isSameAccount] has it: no account to compare is not a refusal).
  static bool _isExpectedAccount(
    DropboxAccount account,
    String? expectedAccount,
    String? expectedAccountId,
  ) {
    final wanted = expectedAccountId?.trim() ?? '';
    final got = account.accountId;
    if (wanted.isNotEmpty && got != null) return wanted == got;
    return isSameAccount(expectedAccount, account.email ?? account.displayName);
  }

  /// How a refused account is named to the diver: its email, with its
  /// workspace where it has one, so a work account behind the same email
  /// as the expected one does not read as that very account. The
  /// "address (Team)" form is relied on: the different-account dialog
  /// compares the address part with the expected one.
  static String _mismatchLabel(DropboxAccount account, String? signedInAs) {
    final name = signedInAs ?? account.accountId ?? '';
    final team = account.teamName;
    return team == null ? name : '$name ($team)';
  }

  /// The `account_id` of the stored connection, or null when Dropbox is not
  /// connected. A connection saved before the id was kept asks Dropbox, and
  /// the answer is the caller's to keep (the roster row): it is never written
  /// back to the connection, since that write could not be atomic with a
  /// sign-in replacing it, and a stale copy would then restore the old
  /// refresh token over the new one. Errors propagate (a refused token, no
  /// network), and the stored connection is never cleared by them.
  Future<String?> currentAccountId() async {
    final auth = await _store.load();
    if (auth == null) return null;
    final stored = auth.accountId;
    if (stored != null) return stored;
    // With a token for this very connection, not the cached one: a manager
    // outlives a sign-in that replaces its connection, and a token cached (or
    // a refresh started) before it still belongs to the old account, whose
    // id would then be kept for the new one.
    final tokens = await _requestToken({
      'grant_type': 'refresh_token',
      'refresh_token': auth.refreshToken,
      'client_id': appKey,
    });
    final accountId = (await _fetchAccount(
      tokens['access_token']! as String,
    )).accountId;
    if (accountId == null) return null;
    // Re-read: a sign-in may have replaced the connection meanwhile, and this
    // answer belongs to the old one.
    final current = await _store.load();
    if (current == null || current.refreshToken != auth.refreshToken) {
      return current?.accountId;
    }
    return accountId;
  }

  /// Ends the token of an account that was refused, so that account's list of
  /// connected apps does not keep Submersion. Best effort: the app keeps
  /// nothing of it either way.
  Future<void> _revokeRefused(String token) async {
    try {
      await _http.post(_revokeUri, headers: {'Authorization': 'Bearer $token'});
    } on Exception catch (e) {
      _log.warning('Dropbox token revoke failed (ignored): $e');
    }
  }

  /// A currently valid access token, refreshing through the stored refresh
  /// token when needed. Concurrent callers share one refresh request.
  Future<String> getAccessToken() {
    final token = _accessToken;
    final expiry = _accessTokenExpiry;
    if (token != null && expiry != null && _now().isBefore(expiry)) {
      return Future.value(token);
    }
    return _refreshInFlight ??= _refreshAccessToken().whenComplete(() {
      _refreshInFlight = null;
    });
  }

  /// Drops the cached access token so the next [getAccessToken] refreshes.
  /// Called by the API client when Dropbox rejects a token mid-flight.
  void invalidateAccessToken() {
    _accessToken = null;
    _accessTokenExpiry = null;
  }

  /// The stored connection, or null when Dropbox is not connected.
  Future<DropboxAuthData?> loadAuth() => _store.load();

  /// Revokes the session best-effort (a network failure must not block
  /// disconnecting) and clears the stored connection.
  Future<void> disconnect() async {
    try {
      final token = await getAccessToken();
      await _http.post(_revokeUri, headers: {'Authorization': 'Bearer $token'});
    } on Exception catch (e) {
      _log.warning('Dropbox token revoke failed (ignored): $e');
    }
    invalidateAccessToken();
    await _store.clear();
    _log.info('Dropbox disconnected');
  }

  Future<String> _refreshAccessToken() async {
    final auth = await _store.load();
    if (auth == null) {
      throw const CloudStorageException(
        'Dropbox is not connected. Connect Dropbox in the Cloud Sync '
        'settings.',
      );
    }
    final tokens = await _requestToken({
      'grant_type': 'refresh_token',
      'refresh_token': auth.refreshToken,
      'client_id': appKey,
    });
    return _cacheAccessToken(tokens);
  }

  /// POSTs [form] to the token endpoint and returns the decoded JSON.
  /// 4xx means the grant was rejected (bad code, revoked refresh token);
  /// the stored blob is intentionally NOT cleared -- only an explicit
  /// disconnect destroys credentials.
  Future<Map<String, Object?>> _requestToken(Map<String, String> form) async {
    final http.Response response;
    try {
      response = await _http.post(_tokenUri, body: form);
    } on Exception catch (e, st) {
      throw CloudStorageException('Could not reach Dropbox', e, st);
    }
    // Dropbox's own refusals. Not every 4xx: a 429 is a rate limit, and must
    // not ask a diver to sign in again.
    if (response.statusCode == 400 || response.statusCode == 401) {
      throw CloudAccessRefusedException(
        'Dropbox rejected the authorization. Reconnect Dropbox in '
        'the Cloud Sync settings.',
        _bodySummary(response),
      );
    }
    if (response.statusCode != 200) {
      throw CloudStorageException(
        'Dropbox authorization failed (${response.statusCode})',
        _bodySummary(response),
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const CloudStorageException(
        'Unexpected response from Dropbox authorization.',
      );
    }
    if (decoded is! Map<String, Object?> ||
        decoded['access_token'] is! String) {
      throw const CloudStorageException(
        'Unexpected response from Dropbox authorization.',
      );
    }
    return decoded;
  }

  String _cacheAccessToken(Map<String, Object?> tokens) {
    final token = tokens['access_token'] as String;
    final expiresIn = tokens['expires_in'];
    final seconds = expiresIn is int ? expiresIn : 14400;
    _accessToken = token;
    _accessTokenExpiry = _now()
        .add(Duration(seconds: seconds))
        .subtract(_expiryMargin);
    return token;
  }

  /// The account /users/get_current_account answers for.
  Future<DropboxAccount> _fetchAccount(String accessToken) async {
    final response = await _http.post(
      _accountUri,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
      },
      body: 'null',
    );
    if (response.statusCode != 200) {
      throw http.ClientException('account fetch ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, Object?>) return const DropboxAccount();
    return DropboxAccount.fromJson(decoded);
  }

  static String _bodySummary(http.Response response) {
    final body = response.body;
    return body.length <= 200 ? body : body.substring(0, 200);
  }
}
