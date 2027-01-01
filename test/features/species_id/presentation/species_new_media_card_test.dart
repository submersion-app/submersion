import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/repositories/dive_media_batch_repository.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_planner.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/data/services/species_new_media.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_new_media_card.dart';

import '../../../helpers/test_database.dart';
import '../../media/presentation/support/media_widget_harness.dart';
import '../domain/manifest_fixture.dart';

/// Dives with media added after a moment, as the logbook would answer.
class _Repository extends DiveMediaBatchRepository {
  _Repository(this.added);

  final Map<int, List<String>> added;
  final askedAfter = <int?>[];

  @override
  Future<List<String>> diveIdsWithMedia({
    String? diverId,
    int? addedAfter,
  }) async {
    askedAfter.add(addedAfter);
    return added[addedAfter] ?? const [];
  }
}

MediaItem _photo(String id, String diveId) => MediaItem(
  id: id,
  diveId: diveId,
  mediaType: MediaType.photo,
  localPath: '/here.jpg',
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// Home's hint for new photos and videos not yet checked (issue #5127).
void main() {
  final pack = InstalledPack(
    manifest: SpeciesPackManifest.parse(manifestJson()),
    directory: '/pack',
    detectorPaths: const ['/pack/detector.mlpackage'],
    classifierPath: '/pack/classifier.mlpackage',
  );

  late SharedPreferences prefs;
  late _Repository repository;
  late SpeciesBatchRun batch;
  late DiveSpeciesRun runs;
  late Completer<void> gate;

  SpeciesBatchPlanner planner() => SpeciesBatchPlanner(
    mediaForDives: (ids) async => {
      for (final id in ids) id: [_photo('p-$id', id)],
    },
    placesOf: (ids) async => {
      for (final id in ids) id: (exists: true, site: null, entry: null),
    },
    upToDate: (_, _) async => const {},
    withOpenSuggestions: (_) async => const {},
    canApply: () => false,
    libraryOriginalHere: (_) async => true,
    fileExists: (_) => true,
  );

  setUp(() async {
    // The hint refreshes on media and analysis changes, read from here.
    await setUpTestDatabase();
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
    SharedPreferences.setMockInitialValues({SpeciesNewMediaMark.key: 1000});
    prefs = await SharedPreferences.getInstance();
    repository = _Repository({
      1000: ['d1', 'd2'],
    });
    gate = Completer<void>();
    runs = DiveSpeciesRun(
      mediaForDive: (diveId) async => [_photo('p-$diveId', diveId)],
      diveLocation: (_) async => (exists: true, site: null, entry: null),
      request: (_, _) async {
        await gate.future;
        return RunItemOutcome.done;
      },
      cancel: (_) {},
      applyAll: (_, _) async => 0,
      databaseGeneration: () => 0,
    );
    batch = SpeciesBatchRun(
      runs: () => runs,
      databaseGeneration: () => 0,
      isReverted: (_) async => false,
      newOperationId: () => 'op',
    );
  });
  tearDown(() async {
    if (!gate.isCompleted) gate.complete();
    await tearDownTestDatabase();
  });

  Future<void> pump(WidgetTester tester, {InstalledPack? installed}) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesNewMediaMarkProvider.overrideWithValue(
            SpeciesNewMediaMark(prefs),
          ),
          installedSpeciesPackProvider.overrideWith(
            (ref) async => installed ?? pack,
          ),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          diveMediaBatchRepositoryProvider.overrideWithValue(repository),
          speciesBatchPlannerProvider.overrideWithValue(planner()),
          speciesBatchRunProvider.overrideWith((ref) => batch),
        ],
        home: const Scaffold(body: SpeciesNewMediaCard()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('offers the new media and what it would look at', (tester) async {
    await pump(tester);

    expect(find.text('New photos and videos'), findsOne);
    expect(
      find.text(
        '2 dives with new photos and videos: 2 photos and videos not yet '
        'checked for species.',
      ),
      findsOne,
    );
    expect(repository.askedAfter, [1000]);
  });

  testWidgets('Not now hides it until more come', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const ValueKey('species_new_media_dismiss')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('species_new_media')), findsNothing);
    expect(prefs.getInt(SpeciesNewMediaMark.key), greaterThan(1000));
  });

  testWidgets('Find species opens the confirmation for those dives, and a '
      'run started marks them seen', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const ValueKey('species_new_media_find')));
    await tester.pumpAndSettle();
    expect(find.text('2 dives, 2 photos and videos to look at.'), findsOne);
    await tester.tap(find.byKey(const ValueKey('species_batch_start')));
    await tester.pumpAndSettle();

    expect(batch.state!.diveCount, 2);
    expect(prefs.getInt(SpeciesNewMediaMark.key), greaterThan(1000));
    // A run going looks at them anyway: no hint meanwhile.
    expect(find.byKey(const ValueKey('species_new_media')), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('backing out of the confirmation keeps the hint', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const ValueKey('species_new_media_find')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(prefs.getInt(SpeciesNewMediaMark.key), 1000);
    expect(find.byKey(const ValueKey('species_new_media')), findsOne);
  });

  testWidgets('without a model, no hint', (tester) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesNewMediaMarkProvider.overrideWithValue(
            SpeciesNewMediaMark(prefs),
          ),
          installedSpeciesPackProvider.overrideWith((ref) async => null),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          diveMediaBatchRepositoryProvider.overrideWithValue(repository),
        ],
        home: const Scaffold(body: SpeciesNewMediaCard()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('species_new_media')), findsNothing);
    expect(repository.askedAfter, isEmpty);
  });
}
