import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_page.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_compare_page.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_model_page.dart';

/// The catalogue browser's address (issue #5301).
const String kCatalogueBrowserPath = '/equipment/catalogue';

/// The browser, opened on [type], [maker] and [words] when given.
String catalogueBrowserLocation({
  EquipmentType? type,
  String? maker,
  String? words,
}) => Uri(
  path: kCatalogueBrowserPath,
  queryParameters: {
    'type': ?type?.name,
    'maker': ?maker,
    if (words != null && words.isNotEmpty) 'words': words,
  },
).toString().replaceFirst(RegExp(r'\?$'), '');

/// A catalogue model's own page.
String catalogueRecordLocation(String recordId) =>
    '$kCatalogueBrowserPath/${Uri.encodeComponent(recordId)}';

/// Compare, on [recordIds] in the order given.
String catalogueCompareLocation(List<String> recordIds) => Uri(
  path: '$kCatalogueBrowserPath/compare',
  queryParameters: {'ids': recordIds.join(',')},
).toString();

/// The catalogue's routes, children of `/equipment`. They go before its
/// `:equipmentId` catch-all, which would otherwise read "catalogue" as an
/// item's id.
List<RouteBase> catalogueBrowserRoutes() => [
  GoRoute(
    path: 'catalogue',
    name: 'equipmentCatalogue',
    builder: (context, state) {
      final query = state.uri.queryParameters;
      return CatalogueBrowserPage(
        initialType: EquipmentType.values.asNameMap()[query['type']],
        initialMaker: query['maker'],
        initialWords: query['words'],
      );
    },
    routes: [
      // Before ':recordId', which would read "compare" as a model's id.
      GoRoute(
        path: 'compare',
        name: 'equipmentCatalogueCompare',
        builder: (context, state) => CatalogueComparePage(
          ids: [
            for (final id in (state.uri.queryParameters['ids'] ?? '').split(
              ',',
            ))
              if (id.trim().isNotEmpty) id.trim(),
          ],
        ),
      ),
      GoRoute(
        path: ':recordId',
        name: 'equipmentCatalogueModel',
        builder: (context, state) =>
            CatalogueModelPage(recordId: state.pathParameters['recordId']!),
      ),
    ],
  ),
];

/// Opens the browser to pick a model for a gear item, and returns the one
/// picked; null when the diver leaves without one. [typeLocked] keeps an
/// existing item to its own [type].
Future<EquipmentCatalogueRecord?> pickFromCatalogue(
  BuildContext context, {
  required EquipmentType type,
  required bool typeLocked,
  String? maker,
  String? words,
}) {
  final navigator = Navigator.of(context);
  late final Route<EquipmentCatalogueRecord> route;
  route = MaterialPageRoute<EquipmentCatalogueRecord>(
    builder: (_) => CatalogueBrowserPage(
      initialType: type,
      initialMaker: maker,
      initialWords: words,
      typeLocked: typeLocked,
      onPick: (record) {
        // A model page opened from the list sits on top: close back to the
        // list, then hand the pick back.
        navigator.popUntil((r) => r == route);
        navigator.pop(record);
      },
    ),
  );
  return navigator.push(route);
}
