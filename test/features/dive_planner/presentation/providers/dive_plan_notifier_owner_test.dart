import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';

import '../../../../helpers/test_database.dart';

/// A plan's first save belongs to the active diver, and a later save keeps
/// that owner after a switch of profile (issue #4074).
void main() {
  late db.AppDatabase database;

  Future<void> addDiver(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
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

  setUp(() async {
    database = await setUpTestDatabase();
    await addDiver('diver-a');
    await addDiver('diver-b');
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test(
    'the first save writes the active diver, a later save keeps them',
    () async {
      var active = 'diver-a';
      final repository = DivePlanRepository();
      final notifier = DivePlanNotifier(
        repository: repository,
        getCurrentDiverId: () async => active,
      );
      addTearDown(notifier.dispose);
      notifier.addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);

      await notifier.save();
      final id = notifier.planId;
      expect((await repository.getPlan(id))!.diverId, 'diver-a');

      active = 'diver-b';
      await notifier.save();
      expect((await repository.getPlan(id))!.diverId, 'diver-a');
    },
  );

  test('with no active diver the plan is saved unowned', () async {
    final repository = DivePlanRepository();
    final notifier = DivePlanNotifier(repository: repository);
    addTearDown(notifier.dispose);
    notifier.addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);

    await notifier.save();

    expect((await repository.getPlan(notifier.planId))!.diverId, isNull);
  });
}
