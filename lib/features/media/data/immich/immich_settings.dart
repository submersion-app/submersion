import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:submersion/core/services/secure_storage/fallback_secure_storage.dart';

/// The Immich server this device shows photos from. Kept in the device
/// keychain and never synced: the API key reads the whole library.
class ImmichSettings {
  const ImmichSettings({
    required this.serverUrl,
    required this.apiKey,
    this.minutesBefore = 30,
    this.minutesAfter = 60,
  });

  /// Base URL without a trailing slash, e.g. `https://photos.example.com`.
  final String serverUrl;
  final String apiKey;

  /// How far a dive's time window reaches before its entry and after its exit.
  final int minutesBefore;
  final int minutesAfter;

  static String normalizeUrl(String raw) {
    var url = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (url.endsWith('/api')) url = url.substring(0, url.length - 4);
    if (!url.contains('://')) url = 'https://$url';
    return url;
  }

  Map<String, Object?> toJson() => {
    'serverUrl': serverUrl,
    'apiKey': apiKey,
    'minutesBefore': minutesBefore,
    'minutesAfter': minutesAfter,
  };

  static ImmichSettings? tryParse(String? json) {
    if (json == null) return null;
    try {
      final map = jsonDecode(json) as Map<String, Object?>;
      return ImmichSettings(
        serverUrl: map['serverUrl']! as String,
        apiKey: map['apiKey']! as String,
        minutesBefore: map['minutesBefore'] as int? ?? 30,
        minutesAfter: map['minutesAfter'] as int? ?? 60,
      );
    } on Object {
      return null;
    }
  }
}

class ImmichSettingsStore {
  ImmichSettingsStore({FlutterSecureStorage? storage})
    : _storage = FallbackSecureStorage(storage ?? const FlutterSecureStorage());

  final FallbackSecureStorage _storage;

  static const _key = 'immich_connection';

  Future<ImmichSettings?> load() async =>
      ImmichSettings.tryParse(await _storage.read(key: _key));

  Future<void> save(ImmichSettings settings) =>
      _storage.write(key: _key, value: jsonEncode(settings.toJson()));

  Future<void> clear() => _storage.delete(key: _key);
}
