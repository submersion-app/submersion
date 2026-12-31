import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_picture_view.dart';

import '../../domain/species_test_entries.dart';
import 'species_picture_test_support.dart';

SeenSpecies _named(String name, {String? scientific, int dives = 4}) {
  final base = seenEntry(name, dives: dives);
  return base.copyWith(
    species: Species(
      id: name,
      commonName: name,
      scientificName: scientific,
      category: SpeciesCategory.fish,
    ),
  );
}

const _longName = 'Yellowhead Jawfish of the Outer Reef Wall';

/// Pumps [tile] in a column [width] wide, as tall as it asks to be.
Future<void> _pumpTile(
  WidgetTester tester,
  Widget tile, {
  double width = 114,
  TextScaler scaler = TextScaler.noScaling,
}) => pumpPictures(
  tester,
  Center(
    child: MediaQuery(
      data: MediaQueryData(textScaler: scaler),
      child: SizedBox(width: width, child: tile),
    ),
  ),
);

double _heightFor(WidgetTester tester, double width) =>
    SpeciesCard.heightFor(tester.element(find.byType(SpeciesCard)), width);

void main() {
  test('three tiles fit a phone and four the list pane', () {
    expect(kSpeciesCardMaxWidth, 128);
  });

  testWidgets('the name sits under a square picture', (tester) async {
    var tapped = false;
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
        onTap: () => tapped = true,
      ),
    );
    final picture = tester.getRect(find.byType(SpeciesPictureView));
    final name = tester.getRect(find.text('Grouper'));
    expect(picture.size, const Size(114, 114));
    expect(name.top, greaterThanOrEqualTo(picture.bottom));
    await tester.tap(find.byType(SpeciesCard));
    expect(tapped, isTrue);
  });

  testWidgets('a long name takes two lines and no more', (tester) async {
    await _pumpTile(
      tester,
      SpeciesCard(entry: _named(_longName), picture: const NoPicture()),
    );
    final text = tester.widget<Text>(find.text(_longName));
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every tile is the same height whatever the name', (
    tester,
  ) async {
    await _pumpTile(
      tester,
      SpeciesCard(entry: _named('Coney'), picture: const NoPicture()),
    );
    final short = tester.getSize(find.byType(SpeciesCard)).height;
    expect(short, _heightFor(tester, 114));

    await _pumpTile(
      tester,
      SpeciesCard(entry: _named(_longName), picture: const NoPicture()),
    );
    expect(tester.getSize(find.byType(SpeciesCard)).height, short);
  });

  testWidgets('shows New, and no other rarity badge', (tester) async {
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
      ),
    );
    expect(find.text('New'), findsOneWidget);

    for (final rarity in [
      SpeciesRarity.seenOnce,
      SpeciesRarity.notSeenLately,
      SpeciesRarity.mastered,
    ]) {
      await _pumpTile(
        tester,
        SpeciesCard(
          entry: _named('Grouper'),
          picture: const NoPicture(),
          rarity: rarity,
        ),
      );
      expect(
        find.byKey(const ValueKey('species_tile_badge')),
        findsNothing,
        reason: '$rarity',
      );
    }
  });

  testWidgets('First seen here wins over New', (tester) async {
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
        firstSeenHere: true,
      ),
    );
    expect(find.text('First seen here'), findsOneWidget);
    expect(find.text('New'), findsNothing);
  });

  testWidgets('the badge stays inside a narrow tile at large text', (
    tester,
  ) async {
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
        firstSeenHere: true,
      ),
      width: 90,
      scaler: const TextScaler.linear(2),
    );
    expect(tester.takeException(), isNull);
    final tile = tester.getRect(find.byType(SpeciesCard));
    final badge = find.text('First seen here');
    expect(tester.getRect(badge).right, lessThanOrEqualTo(tile.right));
    expect(tester.widget<Text>(badge).overflow, TextOverflow.ellipsis);
  });

  testWidgets('no scientific name or dive count on the tile', (tester) async {
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named('Grouper', scientific: 'Epinephelus sp.'),
        picture: const NoPicture(),
      ),
    );
    expect(find.text('Epinephelus sp.'), findsNothing);
    expect(find.text('4 dives'), findsNothing);
  });

  testWidgets('no picture shows the category tile with the name', (
    tester,
  ) async {
    await _pumpTile(
      tester,
      SpeciesCard(entry: _named('Grouper'), picture: const NoPicture()),
    );
    expect(find.byKey(const ValueKey('species_category_tile')), findsOneWidget);
    expect(find.text('Grouper'), findsOneWidget);
  });

  testWidgets('selected draws the two-band ring on the picture', (
    tester,
  ) async {
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
        selected: true,
        onTap: () {},
      ),
    );
    final ring = find.byKey(const ValueKey('species_plate_selected'));
    expect(
      tester.getRect(ring),
      tester.getRect(find.byType(SpeciesPictureView)),
    );
    // Two bands, so one of them stands out from any photo under it.
    final outer = tester.widget<DecoratedBox>(ring);
    final inner = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('species_plate_selected_inner')),
    );
    final scheme = Theme.of(
      tester.element(find.byType(SpeciesCard)),
    ).colorScheme;
    expect(
      (outer.decoration as BoxDecoration).border?.top.color,
      scheme.primary,
    );
    expect(
      (inner.decoration as BoxDecoration).border?.top.color,
      scheme.surface,
    );
  });

  testWidgets('one button to a screen reader, with what the tile leaves out', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named('Grouper', dives: 12),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
        selected: true,
        onTap: () {},
      ),
    );
    expect(
      tester.getSemantics(find.byType(SpeciesCard)),
      matchesSemantics(
        isSelected: true,
        hasSelectedState: true,
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
        label: 'Grouper, 12 dives, New',
      ),
    );
    handle.dispose();
  });

  testWidgets(
    'the screen reader hears the scientific name the tile leaves out',
    (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpTile(
        tester,
        SpeciesCard(
          entry: _named('Grouper', scientific: 'Epinephelus sp.', dives: 12),
          picture: const NoPicture(),
          onTap: () {},
        ),
      );
      expect(
        tester.getSemantics(find.byType(SpeciesCard)).label,
        'Grouper, Epinephelus sp., 12 dives',
      );
      handle.dispose();
    },
  );

  testWidgets('text at 200% does not overflow at 90 wide', (tester) async {
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: _named(_longName),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
      ),
      width: 90,
      scaler: const TextScaler.linear(2),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(SpeciesCard)).height,
      _heightFor(tester, 90),
    );
  });

  testWidgets('a group reads Group, never New (issue #5692)', (tester) async {
    final handle = tester.ensureSemantics();
    final base = _named('Turtle');
    await _pumpTile(
      tester,
      SpeciesCard(
        entry: base.copyWith(species: base.species.copyWith(isGroup: true)),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
      ),
    );
    expect(find.text('Group'), findsOneWidget);
    expect(find.text('New'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Turtle.*Group')), findsOneWidget);
    handle.dispose();
  });
}
