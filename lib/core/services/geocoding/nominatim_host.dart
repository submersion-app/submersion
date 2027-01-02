import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:http/http.dart' as http;

import 'package:submersion/core/network/platform_http_client.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Where the app reads which Nominatim to ask: a file on this repository's
/// main branch, so changing it is a commit and not an app release. A
/// browser may read it there, which it may not from a GitHub release.
///
/// Installed apps ask for this address, so the file must never be moved.
const String kPlaceLookupSettingsUrl =
    'https://raw.githubusercontent.com/submersion-app/submersion/main/config/place-lookup.json';

/// Place lookups are switched off in the hosted settings.
class NominatimSwitchedOff implements Exception {
  const NominatimSwitchedOff();

  @override
  String toString() => 'Place lookups are switched off';
}

/// Nominatim answered with something other than 200. "Nothing here" is a
/// 200 with an error body, so a non-200 is the service itself (rate limit,
/// outage, blocked user agent), which callers must not mistake for "no
/// location details found".
class NominatimStatusException implements Exception {
  const NominatimStatusException(this.statusCode);
  final int statusCode;

  @override
  String toString() => 'Nominatim responded with HTTP $statusCode';
}

/// Where every Nominatim request in the app goes (issue #4663).
///
/// OpenStreetMap's usage policy asks that an app can be moved off its
/// service without a software update. The app reads the address from a hosted
/// file, at most once an hour and only when a lookup is about to be made.
/// The file can name another server or switch lookups off. While it cannot
/// be read, the last address known stands, which to begin with is the
/// public one.
class NominatimHost {
  /// The public service, with nothing read.
  NominatimHost.public() : _createClient = null, _settingsUrl = null;

  /// The one [settingsUrl] names.
  NominatimHost.hosted({
    http.Client Function() createClient = createPlatformHttpClient,
    Uri? settingsUrl,
  }) : _createClient = createClient,
       _settingsUrl = settingsUrl ?? Uri.parse(kPlaceLookupSettingsUrl);

  /// The one every lookup asks. The app's startup makes it a hosted one;
  /// elsewhere, as in tests, it is the public service.
  static NominatimHost current = NominatimHost.public();

  static const Duration _goodFor = Duration(hours: 1);
  static const Duration _retryAfter = Duration(minutes: 5);
  static const Duration _timeout = Duration(seconds: 5);

  static final _log = LoggerService.forClass(NominatimHost);

  final http.Client Function()? _createClient;
  final Uri? _settingsUrl;

  _Settings _settings = const _Settings();
  DateTime? _readAgainAt;
  Future<void>? _reading;

  /// [url], a request to the public service, as a request to the server in
  /// use. Throws [NominatimSwitchedOff] when lookups are off.
  Future<Uri> resolve(Uri url) async {
    if (_isDue) {
      await (_reading ??= _read().whenComplete(() => _reading = null));
    }
    if (!_settings.enabled) throw const NominatimSwitchedOff();
    final base = _settings.baseUrl;
    if (base == null) return url;
    final path = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$path${url.path}', query: url.query);
  }

  bool get _isDue {
    if (_settingsUrl == null) return false;
    final at = _readAgainAt;
    return at == null || !clock.now().isBefore(at);
  }

  Future<void> _read() async {
    var next = _retryAfter;
    final client = _createClient!();
    try {
      final response = await client.get(_settingsUrl!).timeout(_timeout);
      if (response.statusCode != 200) {
        _log.warning('Place lookup settings: status ${response.statusCode}');
      } else if (_Settings.tryParse(response.body) case final settings?) {
        _settings = settings;
        next = _goodFor;
      } else {
        _log.warning('Place lookup settings: unreadable');
      }
    } on Exception catch (e) {
      _log.warning('Place lookup settings: $e');
    } finally {
      client.close();
      _readAgainAt = clock.now().add(next);
    }
  }
}

class _Settings {
  const _Settings({this.enabled = true, this.baseUrl});

  final bool enabled;

  /// Null for the public service.
  final Uri? baseUrl;

  /// The settings in [text], or null when it does not say plainly what to
  /// do. Lookups carry places, so only an `https` address will do.
  static _Settings? tryParse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json case {'nominatim': {'enabled': false}}) {
      return const _Settings(enabled: false);
    }
    if (json case {
      'nominatim': {'enabled': true, 'baseUrl': final String baseUrl},
    }) {
      final url = Uri.tryParse(baseUrl);
      if (url == null || !url.isScheme('https') || url.host.isEmpty) {
        return null;
      }
      return _Settings(baseUrl: url);
    }
    return null;
  }
}
