import 'dart:async';

import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_fetch_service.dart';

/// One site the sheet asked SSI for, answered when the test says so.
class AskedSsiSite {
  AskedSsiSite(this.id);

  final String id;
  final answer = Completer<SsiSiteFetch>();
}

/// A read of SSI's locator that reaches no network.
class FakeSsiSiteFetch implements SsiSiteFetchService {
  final asked = <AskedSsiSite>[];

  @override
  Future<SsiSiteFetch> fetch(String id) {
    final site = AskedSsiSite(id);
    asked.add(site);
    return site.answer.future;
  }

  @override
  void close() {}
}

/// One position the sheet asked the place of.
typedef AskedPlace = ({double latitude, double longitude, String language});

/// A place lookup that answers [place], or throws when there is none, and
/// keeps what it was asked. It holds each answer until [gate] completes
/// when one is set, and throws [failure] in place of an answer when given
/// one.
class FakePlaceLookup implements LocationService {
  FakePlaceLookup([this.place, this.gate, this.failure]);

  final PlaceLookup? place;
  final Completer<void>? gate;
  final Object? failure;
  final asked = <AskedPlace>[];

  @override
  Future<PlaceLookup> reverseGeocode(
    double latitude,
    double longitude, {
    required String languageCode,
  }) async {
    asked.add((
      latitude: latitude,
      longitude: longitude,
      language: languageCode,
    ));
    await gate?.future;
    if (failure case final failure?) throw failure;
    return place ?? (throw Exception('The place lookup broke'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
