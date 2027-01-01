import 'dart:convert';
import 'dart:io' show HttpClient, SocketException;
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/geocoding/nominatim_host.dart';
import 'package:submersion/core/services/geocoding/nominatim_throttle.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/geocoding/sea_area_service.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Check if we're on a mobile platform (iOS/Android)
bool get _isMobile =>
    !HostPlatform.isWeb && (HostPlatform.isIOS || HostPlatform.isAndroid);

/// Nominatim (and, following it, the platform geocoders) reports a handful of
/// administrative "states" that only restate the country: the mainland part of
/// a country that also holds overseas territories. Stored as a region they
/// render as "Metropolitan France, France". Treat them as no region at all.
const _pseudoRegions = <String>{
  'metropolitan france',
  'european netherlands',
  'continental portugal',
  'mainland portugal',
  'metropolitan denmark',
  'european spain',
  'peninsular spain',
};

/// A region string with the country-restating pseudo-regions above removed,
/// and a region that merely repeats [country] dropped too. Returns null when
/// nothing meaningful is left, so callers can `?? next candidate`.
String? normalizeGeocodedRegion(String? region, {String? country}) {
  final trimmed = region?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (_pseudoRegions.contains(lower)) return null;
  if (country != null && country.trim().toLowerCase() == lower) return null;
  return trimmed;
}

/// Nominatim answered with something other than 200. "Nothing here" is a
/// 200 with an error body, so a non-200 is the service itself (rate limit,
/// outage, blocked user agent), which callers must not mistake for "no
/// location details found".
class _NominatimStatusException implements Exception {
  const _NominatimStatusException(this.statusCode);
  final int statusCode;

  @override
  String toString() => 'Nominatim responded with HTTP $statusCode';
}

/// Result of a location capture
class LocationResult {
  final double latitude;
  final double longitude;
  final double? accuracy;
  final String? country;

  /// The geocoder's ISO 3166-1 alpha-2 code for [country] (issue #4426).
  final String? countryCode;
  final String? region;
  final String? locality;
  final String? bodyOfWater;

  /// What the position says about the kind of water (issue #6387).
  final WaterEvidence? water;

  /// True when the position was found but the geocoder could not be
  /// reached, so the empty place fields mean "unknown", not "nothing there".
  final bool geocodeUnavailable;

  const LocationResult({
    required this.latitude,
    required this.longitude,
    this.accuracy,
    this.country,
    this.countryCode,
    this.region,
    this.locality,
    this.bodyOfWater,
    this.water,
    this.geocodeUnavailable = false,
  });

  /// The geocoded part of this result, in the shape the site form consumes.
  PlaceLookup get place => PlaceLookup(
    country: country,
    countryCode: countryCode,
    region: region,
    locality: locality,
    bodyOfWater: bodyOfWater,
    water: water,
    networkFailed: geocodeUnavailable,
  );

  @override
  String toString() =>
      'LocationResult(lat: $latitude, lng: $longitude, country: $country, region: $region)';
}

/// A geocoder's country code as the app stores it: upper-cased, and only
/// when it is two letters (issue #4426). Geocoders give "kr" or "KR"; a
/// blank or odd value is dropped rather than stored.
String? _isoCountryCodeOf(String? raw) {
  final code = raw?.trim().toUpperCase();
  return code != null && _alpha2.hasMatch(code) ? code : null;
}

final RegExp _alpha2 = RegExp(r'^[A-Z]{2}$');

/// Service for handling device GPS location and geocoding
class LocationService {
  /// The language every existing row was geocoded in. Issue #214 pinned
  /// results to English because the platform geocoder answered in the device
  /// locale and split one country across 'Spanien' and 'España'. The pin is
  /// now a synced per-diver setting (issue #1187) whose default is this
  /// value, so unchanged users keep grouping exactly as before.
  static const String defaultLanguageCode = 'en';

  /// Nominatim reverse-geocode URI for the address layer. The language code
  /// is user data (a synced setting), so it is query-encoded rather than
  /// interpolated, which keeps a stray `&` from becoming a second parameter.
  static Uri buildReverseGeocodeUri(
    double latitude,
    double longitude, {
    required String languageCode,
  }) => Uri.parse(
    'https://nominatim.openstreetmap.org/reverse?format=json'
    '&lat=$latitude&lon=$longitude&zoom=10'
    '&accept-language=${Uri.encodeQueryComponent(languageCode)}',
  );

  /// Nominatim reverse-geocode URI for the natural layer, which answers with
  /// the lake, bay or strait a point lies in. zoom=14 keeps the answer to a
  /// named feature rather than the whole region. Nominatim has no ocean or
  /// sea polygons, so open-sea points come back "Unable to geocode"; the
  /// bundled table in [SeaAreaService] covers those instead. `extratags`
  /// brings the feature's `salt` tag, and its outline, simplified to about a
  /// hundred metres, says whether it holds the point (issue #6387).
  static Uri buildNaturalFeatureUri(
    double latitude,
    double longitude, {
    required String languageCode,
  }) => Uri.parse(
    'https://nominatim.openstreetmap.org/reverse?format=json'
    '&lat=$latitude&lon=$longitude&zoom=14&layer=natural&extratags=1'
    '&polygon_geojson=1&polygon_threshold=0.001'
    '&accept-language=${Uri.encodeQueryComponent(languageCode)}',
  );

  /// The name of a water feature from a natural-layer answer, or null when
  /// the hit is not water. The natural layer also carries mountain ranges,
  /// saddles and peaks; class `water` covers lakes, reservoirs and rivers,
  /// and bays and straits arrive as class `natural`.
  static String? bodyOfWaterFromNaturalFeature(Map<String, dynamic> json) {
    final osmClass = json['class'] as String?;
    final type = json['type'] as String?;
    final name = (json['name'] as String?)?.trim();
    if (name == null || name.isEmpty) return null;
    if (osmClass == 'water') return name;
    if (osmClass == 'natural' && (type == 'bay' || type == 'strait')) {
      return name;
    }
    return null;
  }

  /// Nominatim forward-geocode URI, English-pinned: dive centres are matched
  /// by address text, not grouped in statistics.
  static Uri buildForwardGeocodeUri(String address) => Uri.parse(
    'https://nominatim.openstreetmap.org/search?format=json'
    '&q=${Uri.encodeComponent(address)}&limit=1&addressdetails=1'
    '&accept-language=$defaultLanguageCode',
  );

  /// Routes reverse geocoding through the platform geocoder: iOS only.
  ///
  /// Apple's geocoder answers every field in the requested language. The
  /// Android one (Play services) translates only the country name and
  /// returns the region in the local language, and not even consistently:
  /// one Attersee lookup in English mixed 'Oberösterreich' and 'Upper
  /// Austria' across its results. A place name language refresh on Android
  /// therefore wrote local region names back (#1762), so Android shares the
  /// Nominatim path the desktops use.
  ///
  /// Keyed on [defaultTargetPlatform] rather than `Platform.isIOS` so tests
  /// can reach both branches through `debugDefaultTargetPlatformOverride`.
  static bool get _useNativeGeocoder =>
      !HostPlatform.isWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Process-wide spacing for every Nominatim request. Tests replace it with
  /// a zero-gap instance so lookups do not wait a real second each.
  static NominatimThrottle throttle = NominatimThrottle();

  /// How the app names itself to Nominatim, as its usage policy asks.
  static const String userAgent = 'Submersion Dive Log App';

  static final _log = LoggerService.forClass(LocationService);
  static LocationService? _instance;

  LocationService._();

  static LocationService get instance {
    _instance ??= LocationService._();
    return _instance!;
  }

  /// Check if location services are enabled
  Future<bool> isLocationServiceEnabled() async {
    return await Geolocator.isLocationServiceEnabled();
  }

  /// Check current permission status
  Future<LocationPermission> checkPermission() async {
    return await Geolocator.checkPermission();
  }

  /// Request location permission
  Future<LocationPermission> requestPermission() async {
    return await Geolocator.requestPermission();
  }

  /// Get current device location with optional reverse geocoding
  /// Returns null if permission denied or location unavailable
  Future<LocationResult?> getCurrentLocation({
    bool includeGeocoding = true,
    Duration timeout = const Duration(seconds: 15),
    String languageCode = defaultLanguageCode,
  }) async {
    try {
      // Check if location services are enabled
      final serviceEnabled = await isLocationServiceEnabled();
      if (!serviceEnabled) {
        _log.warning('Location services are disabled');
        return null;
      }

      // Check permission
      var permission = await checkPermission();
      final wasNewlyGranted = permission == LocationPermission.denied;
      if (permission == LocationPermission.denied) {
        permission = await requestPermission();
        if (permission == LocationPermission.denied) {
          _log.warning('Location permission denied');
          return null;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        _log.warning('Location permission permanently denied');
        return null;
      }

      // On macOS, Core Location needs time to initialize after a fresh
      // permission grant — the location daemon must start and WiFi
      // positioning must warm up before it can deliver a fix.
      if (wasNewlyGranted && !HostPlatform.isWeb && HostPlatform.isMacOS) {
        _log.info(
          'Fresh permission grant on macOS, waiting for CLLocationManager init...',
        );
        await Future<void>.delayed(const Duration(seconds: 2));
      }

      // Use reduced accuracy on desktop (no GPS hardware — relies on WiFi
      // triangulation) to avoid timeouts waiting for precision that cannot
      // be achieved.
      final accuracy = _isMobile
          ? LocationAccuracy.high
          : LocationAccuracy.medium;

      // Get current position with retries. Desktop platforms (especially
      // macOS) often need multiple attempts as the location manager warms up.
      _log.info('Getting current device location (accuracy: $accuracy)...');
      Position? position;
      final maxAttempts = _isMobile ? 2 : 3;

      for (var attempt = 1; attempt <= maxAttempts; attempt++) {
        try {
          position = await Geolocator.getCurrentPosition(
            locationSettings: LocationSettings(
              accuracy: accuracy,
              timeLimit: timeout,
            ),
          );
          break;
        } catch (e) {
          _log.warning('Location attempt $attempt/$maxAttempts failed: $e');
          if (attempt < maxAttempts) {
            await Future<void>.delayed(Duration(seconds: attempt));
          }
        }
      }

      // Last resort: check for a cached position from a previous session
      if (position == null) {
        _log.info('Live positioning failed, trying last known position...');
        position = await Geolocator.getLastKnownPosition();
        if (position != null) {
          _log.info(
            'Using last known position: ${position.latitude}, ${position.longitude}',
          );
        }
      }

      if (position == null) {
        _log.warning('All location attempts failed');
        return null;
      }

      _log.info(
        'Got position: ${position.latitude}, ${position.longitude} (accuracy: ${position.accuracy}m)',
      );

      PlaceLookup place = const PlaceLookup.empty();

      // Perform reverse geocoding if requested
      if (includeGeocoding) {
        place = await reverseGeocode(
          position.latitude,
          position.longitude,
          languageCode: languageCode,
        );
      }

      return LocationResult(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        country: place.country,
        countryCode: place.countryCode,
        region: place.region,
        locality: place.locality,
        bodyOfWater: place.bodyOfWater,
        water: place.water,
        geocodeUnavailable: place.networkFailed,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get current location',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Reverse geocode a coordinate into country, region and locality, in the
  /// language named by [languageCode] (an ISO 639-1 code such as 'en').
  ///
  /// Uses the platform geocoder on iOS, and OpenStreetMap Nominatim
  /// everywhere else and whenever the iOS geocoder fails. Never throws: a
  /// geocoder that cannot be reached yields [PlaceLookup.unavailable].
  Future<PlaceLookup> reverseGeocode(
    double latitude,
    double longitude, {
    required String languageCode,
  }) async {
    try {
      _log.info('Reverse geocoding: $latitude, $longitude ($languageCode)');

      // Try native geocoding first (iOS only, see _useNativeGeocoder)
      if (_useNativeGeocoder) {
        try {
          // Built per call rather than cached in a static: construction only
          // asks the platform factory for an implementation, and a cached
          // instance would outlive the per-test factory fakes.
          final placemarks = await Geocoding().placemarkFromCoordinates(
            latitude,
            longitude,
            locale: Locale(languageCode),
          );
          if (placemarks.isNotEmpty) {
            final place = placemarks.first;
            _log.info(
              'Native geocoded: ${place.locality}, ${place.administrativeArea}, ${place.country}',
            );
            return await _withBodyOfWater(
              PlaceLookup(
                country: place.country,
                countryCode: _isoCountryCodeOf(place.isoCountryCode),
                region: normalizeGeocodedRegion(
                  place.administrativeArea,
                  country: place.country,
                ),
                locality: place.locality,
              ),
              latitude,
              longitude,
              languageCode,
            );
          }
        } catch (e) {
          _log.warning('Native geocoding failed, trying web fallback: $e');
        }
      }

      // Fallback to OpenStreetMap Nominatim API (works on all platforms)
      final address = await _reverseGeocodeWeb(
        latitude,
        longitude,
        languageCode,
      );
      if (address.networkFailed) return address;
      return await _withBodyOfWater(address, latitude, longitude, languageCode);
    } catch (e, stackTrace) {
      _log.error('Reverse geocoding failed', error: e, stackTrace: stackTrace);
      return const PlaceLookup.unavailable();
    }
  }

  /// Web-based reverse geocoding using OpenStreetMap Nominatim
  Future<PlaceLookup> _reverseGeocodeWeb(
    double latitude,
    double longitude,
    String languageCode,
  ) async {
    try {
      final json = await _fetchNominatimJson(
        buildReverseGeocodeUri(latitude, longitude, languageCode: languageCode),
        languageCode,
      );
      final address = json['address'] as Map<String, dynamic>?;
      if (address == null) return const PlaceLookup.empty();

      final country = address['country'] as String?;
      // Normalize each candidate, not just the first non-null one: if
      // `state` is a pseudo-region it is dropped and `province` / `region`
      // still get their turn.
      final region =
          normalizeGeocodedRegion(
            address['state'] as String?,
            country: country,
          ) ??
          normalizeGeocodedRegion(
            address['province'] as String?,
            country: country,
          ) ??
          normalizeGeocodedRegion(
            address['region'] as String?,
            country: country,
          );
      final locality =
          address['city'] as String? ??
          address['town'] as String? ??
          address['village'] as String?;

      _log.info('Web geocoded: $locality, $region, $country');
      return PlaceLookup(
        country: country,
        countryCode: _isoCountryCodeOf(address['country_code'] as String?),
        region: region,
        locality: locality,
      );
    } on SocketException catch (e) {
      _log.warning('Web reverse geocoding unreachable: $e');
      return const PlaceLookup.unavailable();
    } on _NominatimStatusException catch (e) {
      _log.warning('Web reverse geocoding refused: $e');
      return const PlaceLookup.unavailable();
    } on NominatimSwitchedOff catch (e) {
      _log.warning('Web reverse geocoding refused: $e');
      return const PlaceLookup.unavailable();
    } catch (e) {
      // Not "nothing here": a TLS error, a malformed body or a stalled
      // response. Callers that remember answers must not remember this one
      // (issue #4992).
      _log.warning('Web reverse geocoding failed: $e');
      return const PlaceLookup(addressUnknown: true);
    }
  }

  Future<PlaceLookup> _withBodyOfWater(
    PlaceLookup address,
    double latitude,
    double longitude,
    String languageCode,
  ) async {
    final water = await _lookupBodyOfWater(latitude, longitude, languageCode);
    if (water.failed) return address.copyWith(bodyOfWaterUnknown: true);
    return address.copyWith(bodyOfWater: water.name, water: water.evidence);
  }

  /// The body of water at a coordinate and what it says about the kind of
  /// water, without the address: for a site that misses nothing else (issue
  /// #6387). A sea that holds the position is confirmed as [confirmWater]
  /// does. Never throws: it is [PlaceLookup.unavailable] when OpenStreetMap
  /// cannot be reached, and has [PlaceLookup.bodyOfWaterUnknown] set when
  /// its answer could not be read.
  Future<PlaceLookup> lookUpWater(
    double latitude,
    double longitude, {
    required String languageCode,
  }) async {
    final water = await _lookupBodyOfWater(latitude, longitude, languageCode);
    if (water.unreachable) return const PlaceLookup.unavailable();
    final confirmed = await _confirmed(
      PlaceLookup(
        bodyOfWater: water.name,
        water: water.evidence,
        bodyOfWaterUnknown: water.failed,
      ),
      latitude,
      longitude,
      languageCode,
    );
    return confirmed.unreachable
        ? const PlaceLookup.unavailable()
        : confirmed.lookup;
  }

  /// [lookup] with the sea it found checked against OpenStreetMap, so its
  /// water is certain enough to be written unseen (issue #6387). One more
  /// request, and only for a sea of a known kind that holds the position;
  /// otherwise [lookup] comes back as it is. When it cannot be checked the
  /// sea stays unconfirmed, with [PlaceLookup.bodyOfWaterUnknown] set.
  Future<PlaceLookup> confirmWater(
    PlaceLookup lookup,
    double latitude,
    double longitude, {
    required String languageCode,
  }) async =>
      (await _confirmed(lookup, latitude, longitude, languageCode)).lookup;

  Future<({PlaceLookup lookup, bool unreachable})> _confirmed(
    PlaceLookup lookup,
    double latitude,
    double longitude,
    String languageCode,
  ) async {
    final sea = lookup.water;
    if (sea == null || !sea.canBeConfirmed) {
      return (lookup: lookup, unreachable: false);
    }
    try {
      final json = await _fetchNominatimJson(
        buildNaturalFeatureUri(latitude, longitude, languageCode: languageCode),
        languageCode,
      );
      return (
        lookup: lookup.copyWith(
          water: confirmSea(sea, json, latitude, longitude),
        ),
        unreachable: false,
      );
    } catch (e) {
      _log.warning('Sea could not be confirmed: $e');
      return (
        lookup: lookup.copyWith(bodyOfWaterUnknown: true),
        unreachable: _isUnreachable(e),
      );
    }
  }

  /// Whether [error] is the service itself, unreachable, refusing or
  /// switched off, rather than one answer that went wrong.
  static bool _isUnreachable(Object error) =>
      error is SocketException ||
      error is _NominatimStatusException ||
      error is NominatimSwitchedOff;

  /// Best-effort: any failure here leaves the address result untouched, and
  /// is reported as `failed` so a caller can tell "no water here" from "the
  /// natural layer could not be asked" (issue #4992).
  ///
  /// The bundled ocean and sea table answers first. OpenStreetMap has no
  /// ocean or sea polygons at all, so the natural layer used to answer
  /// "Unable to geocode" for any point in open salt water and to snap to
  /// the nearest land feature near a coast, which left the body of water
  /// empty for most dive sites. Asking the table first also spares
  /// Nominatim a throttled request per marine site, and works with no
  /// signal.
  ///
  /// Inland and coastal fresh water is the other way round: lakes, quarries
  /// and fjord interiors are not in the IHO table, and the natural layer
  /// names them well, so a miss there falls through to the network.
  Future<
    ({String? name, WaterEvidence? evidence, bool failed, bool unreachable})
  >
  _lookupBodyOfWater(
    double latitude,
    double longitude,
    String languageCode,
  ) async {
    final index = await SeaAreaService.load();
    final sea = index?.areaAt(latitude, longitude);
    if (sea != null) {
      final name = sea.area.nameIn(languageCode);
      _log.info('Sea area table: $name');
      return (
        name: name,
        evidence: waterEvidenceOfSea(sea, latitude, longitude),
        failed: false,
        unreachable: false,
      );
    }

    try {
      final json = await _fetchNominatimJson(
        buildNaturalFeatureUri(latitude, longitude, languageCode: languageCode),
        languageCode,
      );
      final water = bodyOfWaterFromNaturalFeature(json);
      _log.info('Natural layer: ${water ?? 'no water feature'}');
      return (
        name: water,
        evidence: waterEvidenceOfFeature(json, latitude, longitude),
        failed: false,
        unreachable: false,
      );
    } catch (e) {
      _log.warning('Body of water lookup failed: $e');
      return (
        name: null,
        evidence: null,
        failed: true,
        unreachable: _isUnreachable(e),
      );
    }
  }

  /// How long one Nominatim request may take, connecting and answering
  /// alike. A bare `HttpClient` has no timeout, so a connection that stalls
  /// after the request is sent would hang a bulk lookup on one site, past
  /// the reach of its Cancel button, which is only checked between sites.
  static const Duration requestTimeout = Duration(seconds: 20);

  /// One Nominatim GET, decoded, from the server [NominatimHost] names for
  /// [publicUrl]. Throws [_NominatimStatusException] on a non-200 status and
  /// [NominatimSwitchedOff] when lookups are off, and lets socket errors
  /// propagate, so callers can tell "offline" and "refused" from "nothing
  /// there"; a request that outlives
  /// [requestTimeout] throws a [TimeoutException]. The client is closed in a
  /// finally so its sockets are released even when the body or the JSON
  /// decode throws. On any failure it is closed with force: a plain close
  /// lets an outstanding request run on, so a stalled connection that just
  /// timed out would keep its socket open until the server gave up.
  Future<Map<String, dynamic>> _fetchNominatimJson(
    Uri publicUrl,
    String languageCode,
  ) async {
    final url = await NominatimHost.current.resolve(publicUrl);
    await throttle.wait();
    final client = HttpClient()..connectionTimeout = requestTimeout;
    client.userAgent = userAgent;
    var answered = false;
    try {
      final request = await client.getUrl(url);
      request.headers.set('Accept-Language', languageCode);
      final response = await request.close().timeout(requestTimeout);
      if (response.statusCode != 200) {
        throw _NominatimStatusException(response.statusCode);
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(requestTimeout);
      final json = jsonDecode(body) as Map<String, dynamic>;
      answered = true;
      return json;
    } finally {
      client.close(force: !answered);
    }
  }

  /// Forward geocode an address to get coordinates
  /// Uses OpenStreetMap Nominatim API
  Future<LocationResult?> forwardGeocode(String address) async {
    if (address.trim().isEmpty) {
      return null;
    }

    try {
      _log.info('Forward geocoding address: $address');

      final url = await NominatimHost.current.resolve(
        buildForwardGeocodeUri(address),
      );

      await throttle.wait();
      final client = HttpClient();
      client.userAgent = userAgent;

      // Close in a finally so the client's sockets are released even when
      // the response body or JSON decode throws.
      try {
        final request = await client.getUrl(url);
        request.headers.set('Accept-Language', 'en');
        final response = await request.close();

        if (response.statusCode == 200) {
          final body = await response.transform(utf8.decoder).join();
          final json = jsonDecode(body) as List<dynamic>;

          if (json.isNotEmpty) {
            final result = json.first as Map<String, dynamic>;
            final lat = double.tryParse(result['lat'] as String? ?? '');
            final lon = double.tryParse(result['lon'] as String? ?? '');

            if (lat != null && lon != null) {
              final addressDetails =
                  result['address'] as Map<String, dynamic>? ?? {};
              final country = addressDetails['country'] as String?;
              // Normalize each candidate so a pseudo-region `state` falls
              // through to `province` / `region` (same as the reverse path).
              final region =
                  normalizeGeocodedRegion(
                    addressDetails['state'] as String?,
                    country: country,
                  ) ??
                  normalizeGeocodedRegion(
                    addressDetails['province'] as String?,
                    country: country,
                  ) ??
                  normalizeGeocodedRegion(
                    addressDetails['region'] as String?,
                    country: country,
                  );
              final locality =
                  addressDetails['city'] as String? ??
                  addressDetails['town'] as String? ??
                  addressDetails['village'] as String?;

              _log.info(
                'Forward geocoded: $lat, $lon ($locality, $region, $country)',
              );
              return LocationResult(
                latitude: lat,
                longitude: lon,
                country: country,
                countryCode: _isoCountryCodeOf(
                  addressDetails['country_code'] as String?,
                ),
                region: region,
                locality: locality,
              );
            }
          }
        }
      } finally {
        client.close();
      }

      _log.warning('Forward geocoding returned no results');
      return null;
    } catch (e, stackTrace) {
      _log.error('Forward geocoding failed', error: e, stackTrace: stackTrace);
      return null;
    }
  }

  /// Calculate distance between two points in meters
  double distanceBetween(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) {
    return Geolocator.distanceBetween(startLat, startLng, endLat, endLng);
  }

  /// Open device location settings (for when permission is permanently denied)
  /// Only works on iOS/Android
  Future<bool> openLocationSettings() async {
    if (!_isMobile) {
      _log.warning('openLocationSettings not supported on this platform');
      return false;
    }
    try {
      return await Geolocator.openLocationSettings();
    } catch (e) {
      _log.warning('Failed to open location settings: $e');
      return false;
    }
  }

  /// Open app settings (for when permission is permanently denied)
  /// Only works on iOS/Android
  Future<bool> openAppSettings() async {
    if (!_isMobile) {
      _log.warning('openAppSettings not supported on this platform');
      return false;
    }
    try {
      return await Geolocator.openAppSettings();
    } catch (e) {
      _log.warning('Failed to open app settings: $e');
      return false;
    }
  }

  /// Check if GPS features are supported on this platform
  bool get isSupported =>
      _isMobile ||
      HostPlatform.isMacOS ||
      HostPlatform.isWindows ||
      HostPlatform.isLinux;
}
