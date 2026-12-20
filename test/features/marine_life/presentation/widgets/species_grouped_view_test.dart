import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/presentation/widgets/seen_species_tile.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_grouped_view.dart';

import '../../domain/species_test_entries.dart';
import 'species_picture_test_support.dart';

final _grouper = seenEntry('Grouper');
final _snapper = seenEntry('Snapper');
final _manta = seenEntry('Manta', category: SpeciesCategory.ray);

Future<void> _pump(
  WidgetTester tester,
  List<SpeciesGroup> groups, {
  required SpeciesGroupBy by,
  bool grid = true,
  Map<String, SpeciesPicture> pictures = const {},
  String? selectedId,
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpPictures(
    tester,
    SpeciesGroupedView(
      groups: groups,
      by: by,
      grid: grid,
      pictures: pictures,
      rarityOf: (_) => null,
      onOpen: (_) {},
      selectedId: selectedId,
    ),
  );
}

void main() {
  testWidgets('none shows every species as a card', (tester) async {
    await _pump(tester, [
      SpeciesGroup(key: 'all', entries: [_grouper, _snapper]),
    ], by: SpeciesGroupBy.none);
    expect(find.byType(SpeciesCard), findsNWidgets(2));
  });

  testWidgets('one grid scrolling one way: no shelf, no See all', (
    tester,
  ) async {
    await _pump(tester, [
      SpeciesGroup(key: 'all', entries: [_grouper, _snapper, _manta]),
    ], by: SpeciesGroupBy.none);
    expect(find.text('See all'), findsNothing);
    final horizontal = tester
        .widgetList<Scrollable>(find.byType(Scrollable))
        .where((s) => s.axisDirection == AxisDirection.right);
    expect(horizontal, isEmpty);
  });

  testWidgets('trip sections include No trip and collapse', (tester) async {
    final places = SpeciesPlaces(
      tripsBySpecies: {
        'Grouper': [
          SpeciesPlace(id: 't1', name: 'Bonaire', sortDate: DateTime.utc(2025)),
        ],
        'Snapper': const [SpeciesPlace(id: null, name: '')],
      },
      sitesBySpecies: const {},
      firstTripBySpecies: const {'Grouper': 't1'},
      firstSiteBySpecies: const {},
    );
    await _pump(
      tester,
      groupSeenSpecies(
        [_grouper, _snapper],
        by: SpeciesGroupBy.trip,
        places: places,
      ),
      by: SpeciesGroupBy.trip,
    );
    expect(find.text('Bonaire'), findsOneWidget);
    expect(find.text('No trip'), findsOneWidget);
    expect(find.text('First seen here'), findsOneWidget);
    expect(find.byType(SpeciesCard), findsNWidgets(2));

    await tester.tap(find.text('Bonaire'));
    await tester.pumpAndSettle();
    expect(find.byType(SpeciesCard), findsOneWidget);
  });

  testWidgets('list mode renders tiles', (tester) async {
    await _pump(
      tester,
      [
        SpeciesGroup(key: 'all', entries: [_grouper]),
      ],
      by: SpeciesGroupBy.none,
      grid: false,
    );
    expect(find.byType(SeenSpeciesTile), findsOneWidget);
    expect(find.byType(SpeciesCard), findsNothing);
  });

  testWidgets('a trip with no name reads as No trip', (tester) async {
    const places = SpeciesPlaces(
      tripsBySpecies: {
        'Grouper': [SpeciesPlace(id: 'gone', name: '')],
      },
      sitesBySpecies: {},
      firstTripBySpecies: {},
      firstSiteBySpecies: {},
    );
    await _pump(
      tester,
      groupSeenSpecies([_grouper], by: SpeciesGroupBy.trip, places: places),
      by: SpeciesGroupBy.trip,
    );
    expect(find.text('No trip'), findsOneWidget);
  });

  testWidgets('sections and cards fit at text scale 2', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(
      tester,
      groupSeenSpecies([_grouper, _snapper], by: SpeciesGroupBy.firstSeen),
      by: SpeciesGroupBy.firstSeen,
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a long trip name stays in its header at ${scale}x text', (
      tester,
    ) async {
      const name = 'Raja Ampat liveaboard, Misool and the Dampier Strait';
      final places = SpeciesPlaces(
        tripsBySpecies: {
          'Grouper': [
            SpeciesPlace(id: 't1', name: name, sortDate: DateTime.utc(2025)),
          ],
        },
        sitesBySpecies: const {},
        firstTripBySpecies: const {'Grouper': 't1'},
        firstSiteBySpecies: const {},
      );
      if (scale != 1) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      await _pump(
        tester,
        groupSeenSpecies([_grouper], by: SpeciesGroupBy.trip, places: places),
        by: SpeciesGroupBy.trip,
      );
      expect(tester.takeException(), isNull);
      // Shortened to one line; the whole name is still what a screen
      // reader hears.
      expect(tester.renderObject<RenderParagraph>(find.text(name)).maxLines, 1);
    });
  }

  testWidgets('section tiles grow when the text size changes', (tester) async {
    final groups = groupSeenSpecies([
      _grouper,
      _snapper,
    ], by: SpeciesGroupBy.firstSeen);
    await _pump(tester, groups, by: SpeciesGroupBy.firstSeen);
    final card = find.byType(SpeciesCard).first;
    final before = tester.getSize(card).height;

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();

    final size = tester.getSize(card);
    expect(size.height, greaterThan(before));
    expect(
      size.height,
      SpeciesCard.heightFor(tester.element(card), size.width),
    );
  });

  testWidgets('list rows show the species picture, not only the newest photo', (
    tester,
  ) async {
    await _pump(
      tester,
      [
        SpeciesGroup(key: 'all', entries: [_grouper]),
      ],
      by: SpeciesGroupBy.none,
      grid: false,
      pictures: {'Grouper': CropPicture(testCrop('cover_crop'))},
    );
    expect(find.byType(IdentificationCrop), findsOneWidget);
  });

  // A phone, a wide phone, the list pane at its default, least and most.
  for (final (width, columns) in [
    (320.0, 3),
    (390.0, 3),
    (440.0, 4),
    (280.0, 2),
    (700.0, 5),
  ]) {
    testWidgets('$columns columns at $width wide', (tester) async {
      await _pump(
        tester,
        [
          SpeciesGroup(
            key: 'all',
            entries: [for (var i = 0; i < 12; i++) seenEntry('Species $i')],
          ),
        ],
        by: SpeciesGroupBy.none,
        width: width,
      );
      final cards = find.byType(SpeciesCard);
      final firstRow = tester.getTopLeft(cards.first).dy;
      final inFirstRow = tester
          .widgetList(cards)
          .indexed
          .where((c) => tester.getTopLeft(cards.at(c.$1)).dy == firstRow)
          .length;
      expect(inFirstRow, columns);
      final size = tester.getSize(cards.first);
      expect(
        size.height,
        SpeciesCard.heightFor(tester.element(cards.first), size.width),
      );
    });
  }

  testWidgets('the selected plate is marked', (tester) async {
    await _pump(
      tester,
      [
        SpeciesGroup(key: 'all', entries: [_grouper, _snapper]),
      ],
      by: SpeciesGroupBy.none,
      selectedId: 'Snapper',
    );
    final cards = tester.widgetList<SpeciesCard>(find.byType(SpeciesCard));
    expect(
      {for (final c in cards) c.entry.species.id: c.selected},
      {'Grouper': false, 'Snapper': true},
    );
  });

  testWidgets('the selected row is marked', (tester) async {
    await _pump(
      tester,
      [
        SpeciesGroup(key: 'all', entries: [_grouper, _snapper]),
      ],
      by: SpeciesGroupBy.none,
      grid: false,
      selectedId: 'Grouper',
    );
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect(tiles.map((t) => t.selected), [true, false]);
  });
}
