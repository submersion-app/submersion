import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/geocoding/nominatim_host.dart';
import 'package:submersion/core/services/geocoding/nominatim_throttle.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_centers/data/services/osm_place_reader.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';

/// What a search came back with. The two are kept apart so a search that
/// failed is never told to the diver as a place that does not exist.
sealed class OsmPlaceSearch {
  const OsmPlaceSearch();
}

/// OpenStreetMap answered, with no [places] when nothing matched.
class OsmPlacesFound extends OsmPlaceSearch {
  const OsmPlacesFound({required this.query, required this.places});

  /// The text these places were found for: the fallback when it was used.
  final String query;
  final List<OsmPlace> places;
}

/// OpenStreetMap refused, took too long, could not be reached, or answered
/// with something unreadable.
class OsmPlaceSearchFailed extends OsmPlaceSearch {
  const OsmPlaceSearchFailed();
}

/// Searches OpenStreetMap for a dive center by name (issue #4663).
///
/// Separate from [LocationService.forwardGeocode], which turns an address
/// into one position and asks for no contact details. Both wait on the same
/// throttle, since Nominatim's one request a second is for the whole app.
class OsmPlaceSearchService {
  OsmPlaceSearchService({
    required http.Client client,
    NominatimThrottle? throttle,
    Duration timeout = const Duration(seconds: 10),
  }) : _client = client,
       _throttle = throttle,
       _timeout = timeout;

  static final _log = LoggerService.forClass(OsmPlaceSearchService);

  final http.Client _client;
  final NominatimThrottle? _throttle;

  /// How long one request may take, its wait for the throttle not counted.
  final Duration _timeout;

  /// Searches for [query], and once more for [fallbackQuery] when that finds
  /// nothing. Place names come back in [languageCode].
  Future<OsmPlaceSearch> search(
    String query, {
    String? fallbackQuery,
    required String languageCode,
  }) async {
    try {
      final places = await _placesFor(query, languageCode);
      if (places.isNotEmpty ||
          fallbackQuery == null ||
          fallbackQuery == query) {
        return OsmPlacesFound(query: query, places: places);
      }
      return OsmPlacesFound(
        query: fallbackQuery,
        places: await _placesFor(fallbackQuery, languageCode),
      );
    } on Exception catch (e, stackTrace) {
      _log.warning(
        'Dive center search failed: ${_reasonOf(e)}',
        stackTrace: stackTrace,
      );
      return const OsmPlaceSearchFailed();
    }
  }

  Future<List<OsmPlace>> _placesFor(String query, String languageCode) async {
    final url = await NominatimHost.current.resolve(
      Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': query,
        'format': 'jsonv2',
        'addressdetails': '1',
        'extratags': '1',
        'limit': '20',
        'accept-language': languageCode,
      }),
    );
    await (_throttle ?? LocationService.throttle).wait();
    final response = await _client
        .get(
          url,
          // A browser names itself, and one that let this through would ask
          // the server's leave first, which Nominatim need not give.
          headers: HostPlatform.isWeb
              ? null
              : const {'User-Agent': LocationService.userAgent},
        )
        .timeout(_timeout);
    if (response.statusCode != 200) {
      throw _Refused(response.statusCode);
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! List) {
      throw const FormatException('Nominatim did not answer with a list');
    }
    return readOsmPlaces(json);
  }

  /// Why a search failed, for the log. The exception itself is not logged:
  /// it can quote the request's URL or the answer, and with them what the
  /// diver searched for, in a file attached to public bug reports.
  static String _reasonOf(Exception e) => switch (e) {
    _Refused(:final status) => 'status $status',
    NominatimSwitchedOff() => 'switched off',
    TimeoutException() => 'no answer in time',
    FormatException() => 'unreadable answer',
    http.ClientException() => 'no connection',
    _ => '${e.runtimeType}',
  };
}

/// An answer other than 200.
class _Refused implements Exception {
  const _Refused(this.status);

  final int status;
}
