import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_header.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_summary_pane.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_grouped_view.dart';

import '../../domain/species_test_entries.dart';
import 'species_picture_test_support.dart';

List<SeenSpecies> _species(int count) => [
  for (var i = 0; i < count; i++)
    seenEntry('s$i', first: DateTime.utc(2020, 1, i + 1)),
];

Future<void> _pump(
  WidgetTester tester, {
  Future<List<SeenSpecies>> Function()? seen,
  ValueChanged<String>? onOpen,
}) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpPictures(
    tester,
    LifeListSummaryPane(onOpen: onOpen ?? (_) {}),
    extra: [
      seenSpeciesProvider.overrideWith(
        (ref) => seen?.call() ?? Future.value(_species(3)),
      ),
      speciesPicturesProvider.overrideWith(
        (ref) async => const <String, SpeciesPicture>{},
      ),
      speciesPracticeStatesProvider.overrideWith((ref) async => const {}),
    ],
  );
}

void main() {
  testWidgets('shows the title, the totals and the growth chart', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('Life list'), findsOneWidget);
    expect(find.byType(LifeListHeader), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(
      tester.widget<LifeListHeader>(find.byType(LifeListHeader)).tileHeight,
      greaterThan(76),
    );
  });

  testWidgets('newest additions are plates, newest first, at most 12', (
    tester,
  ) async {
    await _pump(tester, seen: () async => _species(20));

    expect(find.text('Newest additions'), findsOneWidget);
    final cards = tester
        .widgetList<SpeciesCard>(find.byType(SpeciesCard))
        .toList();
    expect(cards, hasLength(12));
    expect(cards.first.entry.species.id, 's19');
  });

  testWidgets('tapping a plate opens its species', (tester) async {
    String? opened;
    await _pump(tester, onOpen: (id) => opened = id);

    await tester.tap(find.byType(SpeciesCard).first);
    expect(opened, 's2');
  });

  testWidgets('no sightings: totals at zero, no plates, no exception', (
    tester,
  ) async {
    await _pump(tester, seen: () async => const []);

    expect(tester.takeException(), isNull);
    expect(find.byType(LifeListHeader), findsOneWidget);
    expect(find.byType(SpeciesCard), findsNothing);
    expect(find.text('Newest additions'), findsNothing);
  });

  testWidgets('one species shows one plate, not a stretched one', (
    tester,
  ) async {
    await _pump(tester, seen: () async => _species(1));

    expect(find.byType(SpeciesCard), findsOneWidget);
    expect(
      tester.getSize(find.byType(SpeciesCard)).width,
      lessThanOrEqualTo(kSpeciesCardMaxWidth),
    );
  });

  testWidgets('loading and error do not throw', (tester) async {
    final pending = Completer<List<SeenSpecies>>();
    tester.view.physicalSize = const Size(900, 1600);
    addTearDown(tester.view.reset);
    await _pump(tester, seen: () => pending.future);
    expect(tester.takeException(), isNull);

    await _pump(tester, seen: () async => throw StateError('broken'));
    expect(tester.takeException(), isNull);
    expect(find.byType(SpeciesCard), findsNothing);
  });
}
