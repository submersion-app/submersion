import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_filter.dart';
import 'package:submersion/features/change_log/presentation/pages/change_log_entry_page.dart';
import 'package:submersion/features/change_log/presentation/providers/change_log_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../core/database/change_log/change_log_support.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// Undoing part of an entry that touched many dives, chosen by dive (issue
/// #5127): a Find species run over the logbook files one entry, and the
/// diver may want to take back only some dives of it.
void main() {
  late AppDatabase db;
  final repository = ChangeLogRepository();

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    await insertDiver(db, 'me');
    await insertDive(db, 'one', diverId: 'me', notes: 'One before');
    await insertDive(db, 'two', diverId: 'me', notes: 'Two before');
    await insertDive(db, 'three', diverId: 'me', notes: 'Three before');
    await repository.settleAll();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');
    await SyncRepository().clearPendingRecords();
  });

  tearDown(() async {
    SyncCoordinator.reset();
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  Future<String> newestOperation() async {
    await repository.settleAll();
    final feed = await repository.getFeed(
      diverId: 'me',
      filter: const ChangeLogFilter(),
    );
    return feed.first.id;
  }

  Future<Map<String, String?>> notes() async {
    final rows = await db
        .customSelect('SELECT id, notes FROM dives ORDER BY id')
        .get();
    return {
      for (final r in rows) r.read<String>('id'): r.data['notes'] as String?,
    };
  }

  /// One automatic entry over [dives], as a Find species run files.
  Future<String> runOver(List<String> dives) async {
    await ChangeLogScope.automatic(
      db,
      label: 'marine_life_id',
      body: () async {
        for (final d in dives) {
          await db.customStatement(
            "UPDATE dives SET notes = 'tagged' WHERE id = ?",
            [d],
          );
        }
      },
    );
    return newestOperation();
  }

  Future<void> pump(WidgetTester tester, String id) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.reset);
    final overrides = await tester.runAsync(getBaseOverrides);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => ChangeLogEntryPage(operationId: id),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides!,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          changeLogRevertServiceProvider.overrideWithValue(
            ChangeLogRevertService(afterDiveWrites: (_) {}),
          ),
        ].cast(),
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await settle(tester);
  }

  final byDive = find.byKey(const ValueKey('change_log_undo_by_dive'));

  testWidgets('undoes only the dives chosen, and leaves the entry open for '
      'the rest', (tester) async {
    final id = await tester.runAsync(() => runOver(['one', 'two', 'three']));
    await pump(tester, id!);

    await tester.ensureVisible(byDive);
    await tester.tap(byDive);
    await settle(tester);

    final confirm = find.byKey(const ValueKey('change_log_undo_by_dive_go'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(
      find.byKey(const ValueKey('change_log_undo_by_dive_one')),
      findsOneWidget,
    );
    expect(find.text('1 change'), findsNWidgets(3));

    await tester.tap(find.byKey(const ValueKey('change_log_undo_by_dive_two')));
    await settle(tester);
    await tester.tap(confirm);
    await settle(tester);
    // A bulk undo asks first, naming the part it undoes.
    expect(find.text('Undo 1 dive of this entry?'), findsOneWidget);
    await tester.tap(find.text('Revert all'));
    await settle(tester);

    expect(await tester.runAsync(notes), {
      'one': 'tagged',
      'three': 'tagged',
      'two': 'Two before',
    });
    // Part of it went back: the entry is not shown as undone.
    expect(find.text('Reverted'), findsNothing);
  });

  testWidgets('a dive undone is not offered again, and undoing the last '
      'one undoes the entry', (tester) async {
    final id = await tester.runAsync(() => runOver(['one', 'two']));
    await pump(tester, id!);

    Future<void> undo(String dive) async {
      await tester.ensureVisible(byDive);
      await tester.tap(byDive);
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('change_log_undo_by_dive_$dive')));
      await settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('change_log_undo_by_dive_go')),
      );
      await settle(tester);
      await tester.tap(find.text('Revert all'));
      await settle(tester);
    }

    await undo('one');
    // Only one dive left to undo: nothing to choose between.
    expect(byDive, findsNothing);
    expect(find.text('Reverted'), findsNothing);

    // The rest goes with the entry's own undo, which now marks it undone.
    await tester.ensureVisible(find.text('Undo this change'));
    await tester.tap(find.text('Undo this change'));
    await settle(tester);
    await tester.tap(find.text('Revert all'));
    await settle(tester);

    expect(await tester.runAsync(notes), {
      'one': 'One before',
      'three': 'Three before',
      'two': 'Two before',
    });
    expect(find.text('Reverted'), findsOneWidget);
  });

  testWidgets('dives undone one by one undo the entry', (tester) async {
    final id = await tester.runAsync(() => runOver(['one', 'two', 'three']));
    final service = ChangeLogRevertService(afterDiveWrites: (_) {});

    await tester.runAsync(() async {
      for (final dive in ['one', 'two', 'three']) {
        final plan = await service.planOperation(
          id!,
          onlyRoots: {(table: 'dives', id: dive)},
        );
        await service.execute(plan);
        await repository.settleAll();
      }
    });
    final operation = await tester.runAsync(() => repository.getOperation(id!));

    expect(operation!.isReverted, isTrue);
  });

  testWidgets('undoing the whole entry after a dive of it leaves that dive '
      'out of the plan', (tester) async {
    final id = await tester.runAsync(() => runOver(['one', 'two']));
    final service = ChangeLogRevertService(afterDiveWrites: (_) {});

    final plan = await tester.runAsync(() async {
      await service.execute(
        await service.planOperation(
          id!,
          onlyRoots: {(table: 'dives', id: 'one')},
        ),
      );
      await repository.settleAll();
      return service.planOperation(id, leaveOutUndone: true);
    });

    expect(plan!.items.map((i) => i.event.recordId).toSet(), {'two'});
    expect(plan.hasChangedSince, isFalse);
    expect(plan.wholeOperation, isTrue);
  });

  testWidgets('a choice made before the entry settled still sees every '
      'record of its dives', (tester) async {
    final service = ChangeLogRevertService(afterDiveWrites: (_) {});

    final plan = await tester.runAsync(() async {
      await ChangeLogScope.automatic(
        db,
        label: 'marine_life_id',
        body: () async {
          for (final d in ['one', 'two']) {
            await db.customStatement(
              "UPDATE dives SET notes = 'tagged' WHERE id = ?",
              [d],
            );
          }
        },
      );
      // Not settled: the dive roots are not filled in yet.
      final op = await db
          .customSelect('SELECT id FROM change_log_operations')
          .getSingle();
      // As Undo for some dives plans it.
      return service.planOperation(
        op.read<String>('id'),
        onlyRoots: {(table: 'dives', id: 'one')},
        leaveOutUndone: true,
      );
    });

    expect(plan!.items.map((i) => i.event.recordId).toSet(), {'one'});
    // Dive two is still open: undoing dive one is not the whole entry.
    expect(plan.wholeOperation, isFalse);
  });

  testWidgets('an entry that grew after its undo was planned is not marked '
      'undone, and what came since stays to undo', (tester) async {
    final id = await tester.runAsync(() => runOver(['one', 'two']));
    final service = ChangeLogRevertService(afterDiveWrites: (_) {});

    final operation = await tester.runAsync(() async {
      final plan = await service.planOperation(id!, leaveOutUndone: true);
      expect(plan.wholeOperation, isTrue);
      // The run's next dive applies while the undo's dialog is up: the
      // entry is reopened for it.
      await ChangeLogScope.automatic(
        db,
        label: 'marine_life_id',
        operationId: id,
        body: () => db.customStatement(
          "UPDATE dives SET notes = 'tagged' WHERE id = 'three'",
        ),
      );
      await service.execute(plan);
      await repository.settleAll();
      return repository.getOperation(id);
    });

    expect(await tester.runAsync(notes), {
      'one': 'One before',
      'three': 'tagged',
      'two': 'Two before',
    });
    expect(operation!.isReverted, isFalse);

    // Undone again, it now covers what came since and is marked undone.
    final after = await tester.runAsync(() async {
      await service.execute(
        await service.planOperation(id!, leaveOutUndone: true),
      );
      await repository.settleAll();
      return repository.getOperation(id);
    });
    expect((await tester.runAsync(notes))!['three'], 'Three before');
    expect(after!.isReverted, isTrue);
  });

  testWidgets('an undo that finishes while the entry is being written to '
      'leaves it open', (tester) async {
    final id = await tester.runAsync(() => runOver(['one', 'two']));
    final service = ChangeLogRevertService(afterDiveWrites: (_) {});

    final operation = await tester.runAsync(() async {
      final plan = await service.planOperation(id!, leaveOutUndone: true);
      // The run's next dive has reopened the entry and is applying when
      // the undo lands.
      await ChangeLogScope.automatic(
        db,
        label: 'marine_life_id',
        operationId: id,
        body: () => service.execute(plan),
      );
      await repository.settleAll();
      return repository.getOperation(id);
    });

    expect((await tester.runAsync(notes))!['one'], 'One before');
    expect(operation!.isReverted, isFalse);
  });

  testWidgets('Cancel undoes nothing', (tester) async {
    final id = await tester.runAsync(() => runOver(['one', 'two']));
    await pump(tester, id!);

    await tester.ensureVisible(byDive);
    await tester.tap(byDive);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('change_log_undo_by_dive_one')));
    await tester.tap(find.text('Cancel'));
    await settle(tester);

    expect((await tester.runAsync(notes))!['one'], 'tagged');
  });

  testWidgets('an entry about one dive offers no choice by dive', (
    tester,
  ) async {
    final id = await tester.runAsync(() async {
      await ChangeLogScope.automatic(
        db,
        label: 'marine_life_id',
        body: () async {
          await db.customStatement(
            "UPDATE dives SET notes = 'a' WHERE id = 'one'",
          );
          await db.customStatement(
            "UPDATE dives SET max_depth = 12 WHERE id = 'one'",
          );
        },
      );
      return newestOperation();
    });
    await pump(tester, id!);

    expect(byDive, findsNothing);
  });
}

/// Real database work runs outside the fake clock; this lets it land.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}
