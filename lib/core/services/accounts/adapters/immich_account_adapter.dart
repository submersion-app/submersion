import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';

/// Immich servers as accounts (a media acquisition source). The synced row
/// holds the normalized server URL in `accountIdentifier`; the API key stays
/// in this device's keychain as `{"apiKey": ...}`.
class ImmichAccountAdapter extends AccountProviderAdapter
    implements MediaSourceCapable {
  ImmichAccountAdapter({
    required AccountCredentialsStore credentials,
    http.Client? httpClient,
  }) : _credentials = credentials,
       _injectedHttpClient = httpClient;

  final AccountCredentialsStore _credentials;
  final http.Client? _injectedHttpClient;

  /// One connection pool for every client this adapter builds.
  late final http.Client _httpClient = _injectedHttpClient ?? http.Client();

  @override
  AccountKind get kind => AccountKind.immich;

  /// This device's API key for [accountId], or null.
  Future<String?> apiKey(String accountId) async {
    final raw = await _credentials.read(accountId);
    if (raw == null) return null;
    try {
      final key = (jsonDecode(raw) as Map<String, Object?>)['apiKey'];
      return key is String && key.isNotEmpty ? key : null;
    } on Object {
      return null;
    }
  }

  Future<void> saveApiKey(String accountId, String apiKey) =>
      _credentials.write(accountId, jsonEncode({'apiKey': apiKey}));

  /// A client for [account], or null without a key on this device or a
  /// usable server URL on the row.
  Future<ImmichApiClient?> clientFor(domain.ConnectedAccount account) async {
    final url = normalizeImmichBaseUrl(account.accountIdentifier ?? '');
    final key = await apiKey(account.id);
    if (url == null || key == null) return null;
    return ImmichApiClient(url, key, client: _httpClient);
  }

  @override
  Future<AccountStatus> status(domain.ConnectedAccount account) async =>
      await apiKey(account.id) == null
      ? AccountStatus.needsSignIn
      : AccountStatus.signedIn;

  @override
  Future<void> disconnect(domain.ConnectedAccount account) =>
      _credentials.delete(account.id);
}
