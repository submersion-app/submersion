import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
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

/// The built-in row [_catalogued] names, while the diver has not deleted it.
const _idol = Species(
  id: 'sp_idol',
  commonName: 'Moorish Idol',
  scientificName: 'Zanclus cornutus',
  category: SpeciesCategory.fish,
);

/// A logbook's species, as the lookups a suggestion's page uses read them.
class _Species extends SpeciesRepository {
  _Species(this.rows);

  final List<Species> rows;

  @override
  Future<Species?> getSpeciesById(String id) async =>
      rows.where((s) => s.id == id).firstOrNull;

  @override
  Future<Species?> findSpeciesByScientificName(String scientificName) async =>
      rows
          .where(
            (s) =>
                s.scientificName?.toLowerCase() == scientificName.toLowerCase(),
          )
          .firstOrNull;
}

/// What a suggested species looks like on a locked photo or video: the
/// crops of the animals the app named it for, marked as a guess.
void main() {
  setUp(() {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
  });

  final sheet = find.byKey(const ValueKey('species_crop_sheet'));
  final speciesPage = find.byKey(const ValueKey('species_crop_species_page'));

  /// Pumps a viewer whose "open" button opens [shown]'s crops on p1, with
  /// [rows] as its identifications and [species] as its logbook's species.
  /// [scoped] puts those, and the crops, in a scope of the viewer's own
  /// over an app whose logbook has none, as the Identify viewer's is.
  Future<void> pumpOpener(
    WidgetTester tester, {
    required SpeciesSuggestion shown,
    required List<MediaIdentification> rows,
    List<Species> species = const [],
    bool scoped = false,
    MediaType type = MediaType.photo,
    ValueChanged<Duration>? onMoment,
    Locale locale = const Locale('en'),
    PackNames names = PackNames.empty,
  }) async {
    final overrides = await getBaseOverrides();
    final item = testMediaItem(id: 'p1', diveId: 'd1', mediaType: type);
    final viewers = [
      mediaIdentificationRepositoryProvider.overrideWithValue(
        FixedIdentifications(rows),
      ),
      identificationCropProvider.overrideWith(
        (ref, key) async => CropBytes(_pixel),
      ),
      presentCropIdsProvider.overrideWith(
        (ref, _) async => {for (final r in rows) r.id},
      ),
      speciesRepositoryProvider.overrideWithValue(_Species(species)),
    ];
    final logbooks = [
      mediaIdentificationRepositoryProvider.overrideWithValue(
        FixedIdentifications(const []),
      ),
      identificationCropProvider.overrideWith((ref, key) async => null),
      presentCropIdsProvider.overrideWith((ref, _) async => const {}),
      speciesRepositoryProvider.overrideWithValue(_Species(const [])),
    ];
    // As the suggestion's chip does, the opener shows the names.
    final opener = Consumer(
      builder: (context, ref, _) => TextButton(
        key: ValueKey(packNamesNow(ref)),
        onPressed: () => openSuggestionCrops(
          context,
          ref,
          item: item,
          suggestion: shown,
          onMoment: onMoment,
        ),
        child: const Text('open'),
      ),
    );
    final router = GoRouter(
      initialLocation: '/viewer',
      routes: [
        GoRoute(
          path: '/viewer',
          builder: (_, _) => Scaffold(
            body: scoped
                ? ProviderScope(overrides: viewers, child: opener)
                : opener,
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
        locale: locale,
        overrides: [
          ...overrides,
          ...(scoped ? logbooks : viewers),
          packNamesProvider.overrideWith((ref) async => names),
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

  // Issue #5448: a species outside the catalogue in the app's language.
  testWidgets('shows the pack\'s name for the app\'s language', (tester) async {
    await pumpOpener(
      tester,
      shown: suggestion(chromis, cropId: 'a'),
      rows: [ruleId('a')],
      locale: const Locale('de'),
      names: const PackNames({
        2: {'de': 'Brauner Chromis'},
      }),
    );
    expect(find.text('Brauner Chromis'), findsOneWidget);
    expect(find.text('Brown Chromis'), findsNothing);
  });

  testWidgets('in a viewer with its own scope, the crops are read there '
      '(the Identify viewer)', (tester) async {
    await pumpOpener(
      tester,
      shown: suggestion(chromis, cropId: 'a'),
      rows: [ruleId('a')],
      scoped: true,
    );
    expect(sheet, findsOneWidget);
    final large = find.byKey(const ValueKey('species_crop_large'));
    expect(
      find.descendant(of: large, matching: find.byType(Image)),
      findsOneWidget,
    );
    expect(find.text('Image not on this device'), findsNothing);
  });

  group('the species page', () {
    testWidgets('a species the logbook does not hold has none', (tester) async {
      await pumpOpener(
        tester,
        shown: suggestion(chromis, cropId: 'a'),
        rows: [ruleId('a')],
      );
      expect(sheet, findsOneWidget);
      expect(speciesPage, findsNothing);
    });

    testWidgets('a catalogue species opens its own page', (tester) async {
      await pumpOpener(
        tester,
        shown: suggestion(_catalogued, cropId: 'a'),
        rows: [ruleId('a')],
        species: const [_idol],
      );
      await tester.tap(speciesPage);
      await tester.pumpAndSettle();
      expect(find.text('DETAIL sp_idol'), findsOneWidget);
      expect(sheet, findsNothing);
    });

    testWidgets('a catalogue species the diver deleted offers no page', (
      tester,
    ) async {
      await pumpOpener(
        tester,
        shown: suggestion(_catalogued, cropId: 'a'),
        rows: [ruleId('a')],
      );
      expect(sheet, findsOneWidget);
      expect(speciesPage, findsNothing);
    });

    testWidgets("a species the diver logged as their own opens that one's "
        'page, as accepting it would tag', (tester) async {
      await pumpOpener(
        tester,
        shown: suggestion(chromis, cropId: 'a'),
        rows: [ruleId('a')],
        species: const [
          Species(
            id: 'sp_mine',
            commonName: 'My chromis',
            scientificName: 'chromis multilineata',
            category: SpeciesCategory.fish,
          ),
        ],
      );
      await tester.tap(speciesPage);
      await tester.pumpAndSettle();
      expect(find.text('DETAIL sp_mine'), findsOneWidget);
    });

    testWidgets('with no crop to show, a catalogue species opens its page', (
      tester,
    ) async {
      await pumpOpener(
        tester,
        shown: suggestion(_catalogued, cropId: 'gone'),
        rows: const [],
        species: const [_idol],
      );
      expect(sheet, findsNothing);
      expect(find.text('DETAIL sp_idol'), findsOneWidget);
    });

    testWidgets('with no crop and no page, nothing opens', (tester) async {
      await pumpOpener(
        tester,
        shown: suggestion(chromis, cropId: 'gone'),
        rows: const [],
      );
      expect(sheet, findsNothing);
      expect(find.textContaining('DETAIL'), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });

  testWidgets('on a video, a time it was seen plays the video from there', (
    tester,
  ) async {
    MediaIdentification track(String id, int startMs) => ruleId(id).copyWith(
      startMs: () => startMs,
      endMs: () => startMs + 2000,
      bestMs: () => startMs,
    );
    Duration? played;
    await pumpOpener(
      tester,
      type: MediaType.video,
      shown: suggestion(chromis, cropId: 'a', ids: ['a', 'b', 'pending']),
      rows: [
        track('b', 30000),
        track('a', 4000),
        // Not named yet: no crop, and no time.
        ruleId('pending').copyWith(startMs: () => 50000, endMs: () => 51000),
      ],
      onMoment: (at) => played = at,
    );
    expect(find.text('2 in this video'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('species_crop_moment_50000')),
      findsNothing,
    );
    final time = find.byKey(const ValueKey('species_crop_moment_4000'));
    await tester.ensureVisible(time);
    await tester.pumpAndSettle();
    await tester.tap(time);
    await tester.pumpAndSettle();
    expect(played, const Duration(seconds: 4));
    expect(sheet, findsNothing);
  });
}
