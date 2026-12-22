import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The saved plans list shows the active diver's plans and the unowned ones,
/// and follows a switch of profile (issue #4074).
void main() {
  late db.AppDatabase database;

  setUp(() async {
    database = await setUpTestDatabase();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in ['diver-a', 'diver-b']) {
      await database
          .into(database.divers)
          .insert(
            db.DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: now,
              updatedAt: now,
            ),
          );
    }
    final repository = DivePlanRepository();
    final when = DateTime(2026, 12, 6);
    for (final (id, owner) in [
      ('mine', 'diver-a'),
      ('theirs', 'diver-b'),
      ('unowned', null),
    ]) {
      await repository.savePlan(
        DivePlan(
          id: id,
          name: id,
          diverId: owner,
          createdAt: when,
          updatedAt: when,
        ),
      );
    }
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('lists the active diver\'s plans and the unowned, and follows a '
      'profile switch', () async {
    final container = ProviderContainer(
      overrides: [
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final active = container.read(currentDiverIdProvider.notifier);
    final sub = container.listen(divePlanSummariesProvider, (_, _) {});
    addTearDown(sub.close);

    await active.setCurrentDiver('diver-a');
    expect(
      (await container.read(
        divePlanSummariesProvider.future,
      )).map((s) => s.id).toSet(),
      {'mine', 'unowned'},
    );

    await active.setCurrentDiver('diver-b');
    expect(
      (await container.read(
        divePlanSummariesProvider.future,
      )).map((s) => s.id).toSet(),
      {'theirs', 'unowned'},
    );
  });
}
