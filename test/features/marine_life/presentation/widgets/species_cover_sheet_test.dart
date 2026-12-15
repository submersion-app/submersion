import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_cover_sheet.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_strip_tiles.dart';

import 'species_picture_test_support.dart';

/// The sheet the hero's Change cover opens (issue #5771).
void main() {
  final crop = testCrop('i1');
  final photo = testPhoto('p2');

  /// Pumps a button that opens the sheet; returns the choices it made.
  Future<List<SpeciesCoverChoice?>> pump(
    WidgetTester tester, {
    List<SpeciesStripEntry>? entries,
    bool hasCover = true,
    bool canAddFromOutside = true,
    Size size = const Size(430, 932),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final choices = <SpeciesCoverChoice?>[];
    await pumpPictures(
      tester,
      // The assertions read English text.
      locale: const Locale('en'),
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => choices.add(
              await showSpeciesCoverSheet(
                context,
                entries:
                    entries ??
                    speciesStripEntries(crops: [crop], uncropped: [photo]),
                hasCover: hasCover,
                canAddFromOutside: canAddFromOutside,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return choices;
  }

  Finder tile(String key) =>
      find.byKey(ValueKey('species_cover_sheet_tile_$key'));

  testWidgets('tapping a photo tile returns it', (tester) async {
    final choices = await pump(tester);
    await tester.tap(tile('p2'));
    await tester.pumpAndSettle();
    expect(choices, [const CoverFromTile(mediaId: 'p2')]);
  });

  testWidgets('a crop tile returns its identification', (tester) async {
    final choices = await pump(tester);
    await tester.tap(tile('i1'));
    await tester.pumpAndSettle();
    expect(choices, [
      const CoverFromTile(mediaId: 'm_i1', identificationId: 'i1'),
    ]);
  });

  testWidgets('outside and automatic return their choices', (tester) async {
    final choices = await pump(tester);
    expect(find.text('Choose a cover'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('species_cover_sheet_outside')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('species_cover_sheet_automatic')),
    );
    await tester.pumpAndSettle();
    expect(choices, [const CoverFromOutside(), const CoverAutomatic()]);
  });

  testWidgets('the cover tile is announced as the cover', (tester) async {
    await pump(
      tester,
      entries: speciesStripEntries(
        crops: const [],
        uncropped: [photo, testPhoto('p3')],
        coverMediaId: 'p2',
      ),
    );
    // Each tile says which picture it is, so they can be told apart; the
    // cover says so, the rest say what a tap does.
    final cover = tester.getSemantics(tile('p2'));
    final other = tester.getSemantics(tile('p3'));
    expect(cover.label, contains('Picture 1 of 2'));
    expect(cover.value, 'Cover');
    expect(cover.hint, isNot(contains('Use as cover')));
    expect(other.label, contains('Picture 2 of 2'));
    expect(other.hint, 'Use as cover');
  });

  testWidgets('no cover: no Let the app choose', (tester) async {
    await pump(tester, hasCover: false);
    expect(
      find.byKey(const ValueKey('species_cover_sheet_outside')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('species_cover_sheet_automatic')),
      findsNothing,
    );
  });

  testWidgets('a device that links no media offers no outside pick', (
    tester,
  ) async {
    await pump(tester, canAddFromOutside: false);
    expect(
      find.byKey(const ValueKey('species_cover_sheet_outside')),
      findsNothing,
    );
    expect(tile('p2'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('species_cover_sheet_automatic')),
      findsOneWidget,
    );
  });

  testWidgets('no tiles: only the actions', (tester) async {
    await pump(tester, entries: const [], hasCover: false);
    expect(
      find.byKey(const ValueKey('species_cover_sheet_outside')),
      findsOneWidget,
    );
    expect(find.byType(SpeciesStripThumb), findsNothing);
  });

  testWidgets('300 tiles scroll and the actions stay on screen', (
    tester,
  ) async {
    final many = speciesStripEntries(
      crops: const [],
      uncropped: [for (var i = 0; i < 300; i++) testPhoto('p$i')],
    );
    await pump(tester, entries: many);
    final outside = find.byKey(const ValueKey('species_cover_sheet_outside'));
    expect(outside.hitTestable(), findsOneWidget);
    expect(tester.getRect(outside).bottom, lessThanOrEqualTo(932));
  });

  test('speciesStripEntries puts the cover first', () {
    final entries = speciesStripEntries(
      crops: [crop],
      uncropped: [photo],
      coverMediaId: 'p2',
    );
    expect([for (final e in entries) e.key], ['p2', 'i1']);
    expect(entries.first.isCover, isTrue);
  });
}
