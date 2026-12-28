import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_parts.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

import '../../../lake_map/presentation/lake_map_fixtures.dart';
import 'catalogue_browser_harness.dart';

/// Every level of the browser: a field, and chips or a count line, over a
/// list.
const _levels = {
  'the top level': '/sites/catalogue',
  'a search': '/sites/catalogue?q=wreck',
  'a country': '/sites/catalogue?section=wrecks&country=US',
  'the lakes': '/sites/catalogue?section=lakes',
  'a country of lakes': '/sites/catalogue?section=lakes&country=CH',
};

final _records = [for (var i = 0; i < 3; i++) browseRecord('US$i', 'Wreck $i')];

Future<void> _pump(WidgetTester tester, String location, Size size) =>
    pumpBrowser(
      tester,
      records: _records,
      location: location,
      lakesUsable: true,
      lakePack: lakeManifest(),
      size: size,
    );

/// A phone held sideways, and a small one.
const _sideways = Size(640, 360);
const _smallSideways = Size(568, 320);

/// The lakes address with the lake pack in a state that shows a note in
/// place of the list.
Future<void> _pumpLakeNote(
  WidgetTester tester, {
  required Future<LakePackManifest?> Function() pack,
  String location = '/sites/catalogue?section=lakes',
  Size size = _sideways,
  bool loading = false,
}) => pumpBrowser(
  tester,
  location: location,
  lakesUsable: true,
  lakeScreen: pack,
  size: size,
  // A note with a progress bar never settles.
  settle: !loading,
  overrides: [
    if (loading)
      lakePackPendingProvider.overrideWithValue(LakePackCheck.running),
  ],
);

Future<LakePackManifest?> _unreachable() async =>
    throw const LakePackException(LakePackFailure.network, 'no network');

/// Sets the diver's text size for one test.
void _textSize(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  for (final MapEntry(key: name, value: location) in _levels.entries) {
    testWidgets('$name keeps inside a phone held sideways with the keyboard '
        'up', (tester) async {
      await _pump(tester, location, const Size(640, 360));

      // The keyboard leaves the page less than its field and chips need.
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('$name keeps inside a wide window made very short', (
      tester,
    ) async {
      await _pump(tester, location, const Size(1100, 200));

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with the keyboard up the level scrolls as a whole, so the '
      'list under the field can be reached', (tester) async {
    await _pump(tester, _levels['a country']!, const Size(640, 360));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('catalogueRecord_US0'));
    expect(row.hitTestable(), findsNothing, reason: 'under the keyboard');

    await tester.drag(find.byType(CatalogueShortWindow), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(row.hitTestable(), findsOneWidget);
  });

  testWidgets('with room to spare a level does not scroll as a whole: its '
      'list does', (tester) async {
    await _pump(tester, _levels['a country']!, kBrowserPhone);
    final field = find.byKey(const ValueKey('catalogueNarrow'));
    final before = tester.getTopLeft(field);

    await tester.drag(find.byType(CatalogueShortWindow), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(field), before);
  });

  // A field and its chips grow with the diver's text size, and so must the
  // least height a level is laid out in.
  for (final scale in [2.0, 3.0]) {
    for (final MapEntry(key: name, value: location) in _levels.entries) {
      testWidgets('$name keeps inside a phone held sideways at $scale times '
          'the text size', (tester) async {
        _textSize(tester, scale);
        await _pump(tester, location, _sideways);

        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('at three times the text size the countries under the field '
      'and chips can still be reached', (tester) async {
    _textSize(tester, 3);
    await _pump(tester, '/sites/catalogue?section=wrecks', _sideways);
    final country = find.byKey(const ValueKey('catalogueCountry_US'));
    expect(country.hitTestable(), findsNothing, reason: 'below the chips');

    await tester.drag(find.byType(CatalogueShortWindow), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(country.hitTestable(), findsOneWidget);
  });

  group('a note in place of the list of lakes', () {
    testWidgets('that the lake pack could not be reached keeps inside a '
        'small phone held sideways', (tester) async {
      await _pumpLakeNote(tester, pack: _unreachable, size: _smallSideways);

      expect(tester.takeException(), isNull);
      expect(find.text('Retry'), findsOneWidget);
    });

    for (final scale in [1.3, 2.0, 3.0]) {
      testWidgets('that the lake pack could not be reached keeps inside at '
          '$scale times the text size', (tester) async {
        _textSize(tester, scale);
        await _pumpLakeNote(tester, pack: _unreachable);

        expect(tester.takeException(), isNull);
      });

      testWidgets('that the lake pack is on its way keeps inside at $scale '
          'times the text size', (tester) async {
        _textSize(tester, scale);
        await _pumpLakeNote(
          tester,
          pack: () => Completer<LakePackManifest?>().future,
          loading: true,
        );

        expect(tester.takeException(), isNull);
        expect(find.textContaining('Loading lake data'), findsOneWidget);
      });

      testWidgets('that there is no lake data keeps inside at $scale times '
          'the text size', (tester) async {
        _textSize(tester, scale);
        await _pumpLakeNote(tester, pack: () async => null);

        expect(tester.takeException(), isNull);
        expect(find.text('No lake data is available.'), findsOneWidget);
      });

      testWidgets('of a country keeps inside at $scale times the text size, '
          'when the pack could not be reached and when no lake matches', (
        tester,
      ) async {
        _textSize(tester, scale);
        await _pumpLakeNote(
          tester,
          pack: _unreachable,
          location: '/sites/catalogue?section=lakes&country=CH',
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await pumpBrowser(
          tester,
          location: '/sites/catalogue?section=lakes&country=CH&q=zzzz',
          lakesUsable: true,
          lakePack: lakeManifest(),
          size: _sideways,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Nothing here matches "zzzz".'), findsOneWidget);
      });
    }

    testWidgets('scrolls, so its Retry can be reached and asks again', (
      tester,
    ) async {
      _textSize(tester, 2);
      var reads = 0;
      await _pumpLakeNote(
        tester,
        pack: () {
          reads++;
          return _unreachable();
        },
      );
      expect(reads, 1);
      final retry = find.text('Retry');

      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(reads, 2);
    });
  });
}
