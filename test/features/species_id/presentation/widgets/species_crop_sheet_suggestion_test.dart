import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_crop_sheet.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media/presentation/support/media_widget_harness.dart';
import '../../domain/identification_rules_fixtures.dart' show ruleId;
import '../species_id_fakes.dart';

/// A 1x1 PNG: a crop that decodes.
final _pixel = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  ),
);

/// A suggestion the built-in catalogue knows.
const _catalogued = PackCandidate(
  gbifKey: 7,
  scientificName: 'Zanclus cornutus',
  commonName: 'Moorish Idol',
  category: SpeciesCategory.fish,
  catalogId: 'sp_idol',
);

/// What a suggested species looks like on a locked photo or video: the
/// crops of the animals the app named it for, marked as a guess.
void main() {
  setUp(() {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
  });

  final sheet = find.byKey(const ValueKey('species_crop_sheet'));
  final speciesPage = find.byKey(const ValueKey('species_crop_species_page'));

  Future<void> pumpOpener(
    WidgetTester tester, {
    required SpeciesSuggestion shown,
    required List<MediaIdentification> rows,
  }) async {
    final overrides = await getBaseOverrides();
    final item = testMediaItem(id: 'p1', diveId: 'd1');
    final router = GoRouter(
      initialLocation: '/viewer',
      routes: [
        GoRoute(
          path: '/viewer',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => openSuggestionCrops(
                  context,
                  ref,
                  item: item,
                  suggestion: shown,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/species/:id',
          builder: (_, state) =>
              Scaffold(body: Text('DETAIL ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          mediaIdentificationRepositoryProvider.overrideWithValue(
            FixedIdentifications(rows),
          ),
          identificationCropProvider.overrideWith(
            (ref, key) async => CropBytes(_pixel),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the guessed name, marked as a guess, with only the '
      "suggestion's crops", (tester) async {
    await pumpOpener(
      tester,
      shown: suggestion(chromis, cropId: 'a', ids: ['a', 'b']),
      rows: [ruleId('a'), ruleId('b'), ruleId('other')],
    );
    expect(sheet, findsOneWidget);
    expect(find.text('Brown Chromis'), findsOneWidget);
    expect(find.text('Chromis multilineata'), findsOneWidget);
    expect(find.text('Suggested, not tagged'), findsOneWidget);
    expect(find.text('2 in this photo'), findsOneWidget);
  });

  testWidgets('a species outside the catalogue has no species page', (
    tester,
  ) async {
    await pumpOpener(
      tester,
      shown: suggestion(chromis, cropId: 'a'),
      rows: [ruleId('a')],
    );
    expect(sheet, findsOneWidget);
    expect(speciesPage, findsNothing);
  });

  testWidgets('a catalogue species opens its species page', (tester) async {
    await pumpOpener(
      tester,
      shown: suggestion(_catalogued, cropId: 'a'),
      rows: [ruleId('a')],
    );
    await tester.tap(speciesPage);
    await tester.pumpAndSettle();
    expect(find.text('DETAIL sp_idol'), findsOneWidget);
    expect(sheet, findsNothing);
  });

  testWidgets('with no crop to show, a catalogue species opens its page', (
    tester,
  ) async {
    await pumpOpener(
      tester,
      shown: suggestion(_catalogued, cropId: 'gone'),
      rows: const [],
    );
    expect(sheet, findsNothing);
    expect(find.text('DETAIL sp_idol'), findsOneWidget);
  });

  testWidgets('with no crop to show, any other species opens nothing', (
    tester,
  ) async {
    await pumpOpener(
      tester,
      shown: suggestion(chromis, cropId: 'gone'),
      rows: const [],
    );
    expect(sheet, findsNothing);
    expect(find.textContaining('DETAIL'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
