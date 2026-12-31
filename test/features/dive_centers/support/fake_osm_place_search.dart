import 'dart:async';

import 'package:submersion/features/dive_centers/data/services/osm_place_search_service.dart';

/// One search the sheet asked for, answered when the test says so.
class AskedSearch {
  AskedSearch(this.query, this.fallbackQuery, this.languageCode);

  final String query;
  final String? fallbackQuery;
  final String languageCode;
  final answer = Completer<OsmPlaceSearch>();
}

/// An OpenStreetMap search that reaches no network.
class FakeOsmPlaceSearch implements OsmPlaceSearchService {
  final asked = <AskedSearch>[];

  @override
  Future<OsmPlaceSearch> search(
    String query, {
    String? fallbackQuery,
    required String languageCode,
  }) {
    final search = AskedSearch(query, fallbackQuery, languageCode);
    asked.add(search);
    return search.answer.future;
  }
}
