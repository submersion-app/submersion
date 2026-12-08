import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/app_theme_registry.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_color.dart';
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

Future<void> _pumpPlate(
  WidgetTester tester,
  Widget plate, {
  double width = 200,
  TextScaler scaler = TextScaler.noScaling,
}) => pumpPictures(
  tester,
  Center(
    child: MediaQuery(
      data: MediaQueryData(textScaler: scaler),
      child: SizedBox(
        width: width,
        height: speciesCardHeight(width),
        child: plate,
      ),
    ),
  ),
);

void main() {
  test('a plate is 4:5', () {
    expect(kSpeciesPlateAspect, 4 / 5);
    expect(speciesCardHeight(200), 250);
  });

  testWidgets('plate shows name, scientific name, dives and badge', (
    tester,
  ) async {
    var tapped = false;
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named('Grouper', scientific: 'Epinephelus sp.'),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
        onTap: () => tapped = true,
      ),
    );
    expect(find.text('Grouper'), findsOneWidget);
    expect(find.text('Epinephelus sp.'), findsOneWidget);
    expect(find.text('4 dives'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    await tester.tap(find.byType(SpeciesCard));
    expect(tapped, isTrue);
  });

  testWidgets('the scientific name is italic, and absent when there is none', (
    tester,
  ) async {
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named('Grouper', scientific: 'Epinephelus sp.'),
        picture: const NoPicture(),
      ),
    );
    final scientific = tester.widget<Text>(find.text('Epinephelus sp.'));
    expect(scientific.style?.fontStyle, FontStyle.italic);

    await _pumpPlate(
      tester,
      SpeciesCard(entry: _named('Grouper'), picture: const NoPicture()),
    );
    expect(find.text('Grouper'), findsOneWidget);
    expect(find.textContaining('Epinephelus'), findsNothing);
  });

  testWidgets('text sits over the picture, not below it', (tester) async {
    await _pumpPlate(
      tester,
      SpeciesCard(entry: _named('Grouper'), picture: const NoPicture()),
    );
    final picture = tester.getRect(find.byType(SpeciesPictureView));
    final name = tester.getRect(find.text('Grouper'));
    final dives = tester.getRect(find.text('4 dives'));
    expect(picture.contains(name.center), isTrue);
    expect(picture.contains(dives.center), isTrue);
    expect(picture.size, tester.getSize(find.byType(SpeciesCard)));
  });

  testWidgets('no picture shows the category tile with the name', (
    tester,
  ) async {
    await _pumpPlate(
      tester,
      SpeciesCard(entry: _named('Grouper'), picture: const NoPicture()),
    );
    expect(find.byKey(const ValueKey('species_category_tile')), findsOneWidget);
    expect(find.text('Grouper'), findsOneWidget);
  });

  testWidgets('a narrow plate at text scale 2 keeps name, dives and badge', (
    tester,
  ) async {
    final name = 'Very long reef dweller name ' * 2;
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named(name, scientific: 'Epinephelus sp.', dives: 12),
        picture: const NoPicture(),
        rarity: SpeciesRarity.notSeenLately,
        firstSeenHere: true,
      ),
      width: 120,
      scaler: const TextScaler.linear(2),
    );
    expect(tester.takeException(), isNull);
    expect(find.text(name), findsOneWidget);
    expect(find.text('12 dives'), findsOneWidget);
    expect(find.text('Epinephelus sp.'), findsNothing);
    final badge = tester.getRect(find.text('Not seen lately'));
    final title = tester.getRect(find.text(name));
    expect(badge.bottom, lessThanOrEqualTo(title.top));
    final plate = tester.getRect(find.byType(SpeciesCard));
    expect(
      tester.getRect(find.text('12 dives')).bottom,
      lessThanOrEqualTo(plate.bottom),
    );
  });

  testWidgets('a long name drops to one line before the dive count goes', (
    tester,
  ) async {
    final name = 'Very ' * 18;
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named(name, scientific: 'Epinephelus sp.'),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
      ),
      width: 120,
      scaler: const TextScaler.linear(1.6),
    );
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text(name));
    expect(text.overflow, TextOverflow.ellipsis);
    expect(find.text('4 dives'), findsOneWidget);
  });

  testWidgets('a plate narrower than its text padding does not throw', (
    tester,
  ) async {
    await _pumpPlate(
      tester,
      SpeciesCard(entry: _named('Grouper'), picture: const NoPicture()),
      width: 12,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('when nothing fits, the dive count is what stays in view', (
    tester,
  ) async {
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named('Grouper', dives: 7),
        picture: const NoPicture(),
        rarity: SpeciesRarity.newSpecies,
      ),
      width: 90,
      scaler: const TextScaler.linear(3),
    );
    expect(tester.takeException(), isNull);
    final plate = tester.getRect(find.byType(SpeciesCard));
    expect(
      tester.getRect(find.text('7 dives')).bottom,
      lessThanOrEqualTo(plate.bottom),
    );
  });

  testWidgets('a long badge stays inside a narrow plate', (tester) async {
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
        rarity: SpeciesRarity.notSeenLately,
      ),
      width: 100,
      scaler: const TextScaler.linear(2),
    );
    expect(tester.takeException(), isNull);
    final plate = tester.getRect(find.byType(SpeciesCard));
    final badge = find.text('Not seen lately');
    expect(tester.getRect(badge).right, lessThanOrEqualTo(plate.right));
    expect(tester.widget<Text>(badge).overflow, TextOverflow.ellipsis);
  });

  testWidgets('first seen here shows its marker when it fits', (tester) async {
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
        firstSeenHere: true,
      ),
    );
    expect(find.text('First seen here'), findsOneWidget);
    expect(find.text('4 dives'), findsOneWidget);
  });

  testWidgets('selected is announced and drawn', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpPlate(
      tester,
      SpeciesCard(
        entry: _named('Grouper'),
        picture: const NoPicture(),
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
        label: 'Grouper\n4 dives',
      ),
    );
    expect(
      find.byKey(const ValueKey('species_plate_selected')),
      findsOneWidget,
    );
    // Two bands, so one of them stands out from any photo under it.
    final outer = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('species_plate_selected')),
    );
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
    handle.dispose();
  });

  test('text reaches 4.5:1 on the fade over any photo and every tile', () {
    for (final preset in AppThemeRegistry.presets) {
      for (final theme in [preset.lightTheme, preset.darkTheme]) {
        final scrim = speciesPlateScrim(theme.colorScheme);
        final ink = blackOrWhiteOn(scrim.withValues(alpha: 1));
        final grounds = [
          Colors.white,
          Colors.black,
          const Color(0xFF808080),
          for (final category in SpeciesCategory.values)
            colorForSpeciesCategory(category, theme.brightness),
        ];
        for (final ground in grounds) {
          final under = Color.alphaBlend(scrim, ground);
          expect(
            contrastRatio(ink, under),
            greaterThanOrEqualTo(4.5),
            reason: '${preset.id} ${theme.brightness} on $ground',
          );
        }
      }
    }
  });
}
