import 'dart:async';

import 'package:submersion/core/services/geocoding/nominatim_host.dart';
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/geocoding/sea_area_service.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';
import 'package:submersion/core/services/logger_service.dart';

/// How much of a feature's outline a natural-layer request brings along.
enum NaturalOutline { none, simplified, full }

/// One request to Nominatim's natural layer about a position. Throws when it
/// is not answered.
typedef NaturalLayerRequest =
    Future<Map<String, dynamic>> Function(
      double latitude,
      double longitude,
      String languageCode,
      NaturalOutline outline,
    );

/// What the sea table or the natural layer found at a position.
typedef WaterFound = ({
  String? name,
  WaterEvidence? evidence,
  bool failed,
  bool unreachable,
});

/// The body of water at a position and what it says about the kind of water
/// there (issues #1187, #6387).
class WaterLookup {
  const WaterLookup({
    required this.ask,
    required this.nameOf,
    required this.isUnreachable,
  });

  final NaturalLayerRequest ask;

  /// The name of a water feature in an answer, or null when it is none.
  final String? Function(Map<String, dynamic> json) nameOf;

  /// Whether an error is the service itself, unreachable, refusing or
  /// switched off, rather than one answer that went wrong.
  final bool Function(Object error) isUnreachable;

  static final _log = LoggerService.forClass(WaterLookup);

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
  ///
  /// Neither answer is sure of the kind of water: [check] is.
  Future<WaterFound> find(
    double latitude,
    double longitude,
    String languageCode,
  ) async {
    final index = await SeaAreaService.load();
    final sea = index?.areaAt(latitude, longitude);
    if (sea != null) {
      final name = sea.area.nameIn(languageCode);
      _log.info('Found in the sea area table');
      return (
        name: name,
        evidence: waterEvidenceOfSea(sea, latitude, longitude),
        failed: false,
        unreachable: false,
      );
    }

    try {
      final json = await ask(
        latitude,
        longitude,
        languageCode,
        NaturalOutline.none,
      );
      final water = nameOf(json);
      _log.info(
        water == null
            ? 'Natural layer: no water feature'
            : 'Found in the natural layer',
      );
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
        unreachable: isUnreachable(e),
      );
    }
  }

  /// [lookup] with the water [find] found checked against OpenStreetMap. The
  /// outline is asked for only when it decides something: it is the larger
  /// answer by far. `unreachable` is for a service that did not answer at
  /// all, not for an outline it could not send.
  Future<({PlaceLookup lookup, bool unreachable})> check(
    PlaceLookup lookup,
    double latitude,
    double longitude,
    String languageCode,
  ) async {
    final found = lookup.water;
    if (found == null || !found.canBeConfirmed) {
      return (lookup: lookup, unreachable: false);
    }
    // The natural layer has already named a feature.
    var answered = !found.isSea;
    try {
      final WaterEvidence? checked;
      if (found.isSea) {
        var json = await ask(
          latitude,
          longitude,
          languageCode,
          NaturalOutline.none,
        );
        answered = true;
        if (outlineDecides(json)) {
          json = await _askOutline(latitude, longitude, languageCode);
        }
        checked = confirmSea(found, json, latitude, longitude);
      } else {
        checked = waterEvidenceOfFeature(
          await _askOutline(latitude, longitude, languageCode),
          latitude,
          longitude,
        );
      }
      return (lookup: lookup.copyWith(water: checked), unreachable: false);
    } catch (e) {
      _log.warning('Water could not be confirmed: $e');
      return (
        lookup: lookup.copyWith(bodyOfWaterUnknown: true),
        unreachable: !answered && isUnreachable(e),
      );
    }
  }

  /// The feature with its outline: simplified, or in full when Nominatim
  /// takes too long to simplify it. Lake Huron, with its thousands of
  /// islands, never comes back simplified but takes two seconds in full.
  Future<Map<String, dynamic>> _askOutline(
    double latitude,
    double longitude,
    String languageCode,
  ) async {
    try {
      return await ask(
        latitude,
        longitude,
        languageCode,
        NaturalOutline.simplified,
      );
    } catch (e) {
      final tooSlow =
          e is TimeoutException ||
          (e is NominatimStatusException && e.statusCode == 503);
      if (!tooSlow) rethrow;
      _log.warning('Simplified outline took too long, asking in full: $e');
      return ask(latitude, longitude, languageCode, NaturalOutline.full);
    }
  }
}
