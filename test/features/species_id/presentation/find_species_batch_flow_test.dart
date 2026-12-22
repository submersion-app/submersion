import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/repositories/dive_media_batch_repository.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/species_batch_planner.dart';
import 'package:submersion/features/species_id/data/services/species_batch_run.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/find_species_batch_flow.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

import '../../media/presentation/support/media_widget_harness.dart';

/// The logbook's dives, or a failure reading them.
class _Repository extends DiveMediaBatchRepository {
  _Repository(this.ids, {this.failure});

  final List<String> ids;
  final Object? failure;
  String? askedFor;

  @override
  Future<List<String>> diveIdsWithMedia({
    String? diverId,
    int? addedAfter,
  }) async {
    askedFor = diverId;
    if (failure != null) throw failure!;
    return ids;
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

/// Starting Find species over many dives (issue #5127): from the
/// selection, a trip or the logbook, all through one flow.
void main() {
  late SpeciesBatchRun batch;
  late DiveSpeciesRun runs;
  late Completer<void> gate;
  late _Repository repository;
  BulkActionOutcome? outcome;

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

  setUp(() {
    gate = Completer<void>();
    outcome = null;
    repository = _Repository(['d1', 'd2']);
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
  tearDown(() {
    if (!gate.isCompleted) gate.complete();
  });

  Future<void> pump(
    WidgetTester tester,
    Future<void> Function(BuildContext context) onTap,
  ) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesBatchPlannerProvider.overrideWithValue(planner()),
          speciesBatchRunProvider.overrideWith((ref) => batch),
          diveMediaBatchRepositoryProvider.overrideWithValue(repository),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => onTap(context),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  Future<void> dives(BuildContext context) async =>
      outcome = await findSpeciesInDives(context, const ['d1', 'd2']);

  testWidgets('counts, then starts the run and says where to follow it', (
    tester,
  ) async {
    await pump(tester, dives);

    expect(find.text('2 dives, 2 photos and videos to look at.'), findsOne);
    await tester.tap(find.byKey(const ValueKey('species_batch_start')));
    await tester.pumpAndSettle();

    expect(outcome, BulkActionOutcome.completed);
    expect(batch.state!.isActive, isTrue);
    expect(batch.state!.diveCount, 2);
    expect(
      find.text(
        'Finding species in 2 dives. Its progress stays in view on every page.',
      ),
      findsOne,
    );
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('backing out starts nothing and keeps the selection', (
    tester,
  ) async {
    await pump(tester, dives);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(outcome, BulkActionOutcome.cancelled);
    expect(batch.state, isNull);
  });

  testWidgets('a run already going is said, and no count opens', (
    tester,
  ) async {
    batch.start(
      const SpeciesBatchPlan(
        dives: [PlannedDive(diveId: 'd9', items: 1, toLookAt: 1)],
      ),
    );

    await pump(tester, dives);

    expect(outcome, BulkActionOutcome.cancelled);
    expect(find.byKey(const ValueKey('species_batch_start')), findsNothing);
    expect(
      find.text(
        'A search for species is already running. Its progress stays in '
        'view on every page.',
      ),
      findsOne,
    );
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('the logbook is the diver\'s dives with media', (tester) async {
    await pump(tester, findSpeciesInLogbook);

    expect(repository.askedFor, 'me');
    expect(find.text('2 dives, 2 photos and videos to look at.'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('a logbook that cannot be read says so', (tester) async {
    repository = _Repository(const [], failure: StateError('switching'));

    await pump(tester, findSpeciesInLogbook);

    expect(find.byKey(const ValueKey('species_batch_start')), findsNothing);
    expect(find.text('The photos and videos could not be counted.'), findsOne);
  });

  testWidgets('the bulk action runs the flow over the selection', (
    tester,
  ) async {
    BulkAction? action;
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          speciesBatchPlannerProvider.overrideWithValue(planner()),
          speciesBatchRunProvider.overrideWith((ref) => batch),
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) {
              action = findSpeciesBulkAction(context, selected: () => {'d1'});
              return TextButton(
                onPressed: () async => outcome = await action!.onInvoke(),
                child: const Text('go'),
              );
            },
          ),
        ),
      ),
    );

    expect(action!.id, 'find_species');
    expect(action!.label, 'Find species');
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('1 dive, 1 photo or video to look at.'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(outcome, BulkActionOutcome.cancelled);
  });
}
