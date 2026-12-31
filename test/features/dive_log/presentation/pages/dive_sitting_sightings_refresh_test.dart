import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_edit_save_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_sitting_follow_up.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_edit_cards.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_sightings_sitting.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/l10n_test_helpers.dart';
import '../../../../helpers/test_database.dart';

/// What the read-only dive shows once a sitting that changed the species of
/// a stored sighting has been saved (issue #5884): the stored sightings are
/// read again, after the species change is written.
void main() {
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await db.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('me', 'Me', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dives (id, diver_id, dive_date_time, created_at, '
      "updated_at) VALUES ('d1', 'me', 0, 0, 0)",
    );
    for (final (id, name) in [
      ('moray', 'Moray'),
      ('parrot', 'Parrotfish'),
      ('turtle', 'Turtle'),
    ]) {
      await db.customStatement(
        'INSERT INTO species (id, common_name, category) '
        "VALUES ('$id', '$name', 'other')",
      );
    }
    final repo = SpeciesRepository();
    await repo.addSighting(diveId: 'd1', speciesId: 'parrot');
    await repo.addSighting(diveId: 'd1', speciesId: 'moray');
    await repo.addSighting(diveId: 'd1', speciesId: 'turtle');
  });
  tearDown(tearDownTestDatabase);

  testWidgets('a species merged in a sitting shows once saved', (tester) async {
    final container = ProviderContainer(
      overrides: [diveRoleMapProvider.overrideWith((ref) async => {})],
    );
    addTearDown(container.dispose);
    container.listen(diveSightingsProvider('d1'), (_, _) {});
    expect(
      (await container.read(diveSightingsProvider('d1').future)),
      hasLength(3),
    );

    final dives = DiveRepository();
    final dive = (await dives.getDiveById('d1'))!;
    final session = EditSession<Dive>(dive);
    addTearDown(() {
      if (!session.isDisposed) session.dispose();
    });
    startDiveSitting(session, container.read);
    await session.settled();
    final moray = diveSightingsList
        .current(session)!
        .firstWhere((s) => s.speciesId == 'moray');
    diveSightingsList.set(session, [
      for (final s in diveSightingsList.current(session)!)
        if (s.id == moray.id)
          s.copyWith(speciesId: 'parrot', speciesName: 'Parrotfish')
        else
          s,
    ]);

    late DiveSittingFollowUp followUp;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localizedMaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                followUp = DiveSittingFollowUp.read(context, ref);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    final changed = session.changedCardIds;
    final result = await tester.runAsync(() async {
      final saved = (await DiveEditSaveService(dives, TripRepository()).save(
        diveId: 'd1',
        apply: (stored) => diveSittingApply(session, stored),
        changedCardIds: session.changedCardIds,
        alsoWrite: session.hasHeldWrites ? session.runHeldWrites : null,
        alsoWriteIsAChange: session.hasHeldChanges,
      ))!;
      await followUp.run(
        before: saved.before,
        after: saved.after,
        tripDateStretches: saved.tripDateStretches,
        changedCardIds: changed,
        mediaAfterCommit: const [],
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return container.read(diveSightingsProvider('d1').future);
    });

    expect(result!.map((s) => s.speciesName), ['Parrotfish', 'Turtle']);
  });
}
