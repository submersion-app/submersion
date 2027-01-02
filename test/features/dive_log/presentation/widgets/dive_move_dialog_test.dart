import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column, isNull, isNotNull;

import 'package:submersion/core/database/database.dart' hide Diver;
import 'package:submersion/features/dive_log/data/services/dive_move_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_move_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_move_dialog.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  const now = 1700000000000;

  final target = Diver(
    id: 'to',
    name: 'Target diver',
    createdAt: DateTime.fromMillisecondsSinceEpoch(now),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(now),
  );

  setUp(() async {
    db = await setUpTestDatabase();
    await db.batch((batch) {
      batch.insertAll(db.divers, [
        DiversCompanion.insert(
          id: 'from',
          name: 'Source diver',
          createdAt: now,
          updatedAt: now,
        ),
        DiversCompanion.insert(
          id: 'to',
          name: 'Target diver',
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      batch.insert(
        db.dives,
        DivesCompanion.insert(
          id: 'dive',
          diverId: const Value('from'),
          diveDateTime: now,
          diveNumber: const Value(1),
          createdAt: now,
          updatedAt: now,
        ),
      );
      batch.insert(
        db.tags,
        TagsCompanion.insert(
          id: 'tag',
          diverId: const Value('from'),
          name: 'Private tag',
          createdAt: now,
          updatedAt: now,
        ),
      );
      batch.insert(
        db.diveTags,
        DiveTagsCompanion.insert(
          id: 'link',
          diveId: 'dive',
          tagId: 'tag',
          createdAt: now,
        ),
      );
    });
  });

  tearDown(tearDownTestDatabase);

  Future<void> pumpHarness(
    WidgetTester tester, {
    DiveMoveService? moveService,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          allDiversProvider.overrideWith((ref) async => [target]),
          diveMoveServiceProvider.overrideWithValue(
            moveService ?? DiveMoveService(database: db),
          ),
        ],
        child: const _Harness(),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('start-move')));
    await tester.pumpAndSettle();
  }

  testWidgets('target selection then cancel leaves the move untouched', (
    tester,
  ) async {
    await pumpHarness(tester);
    await tester.tap(find.text('Target diver'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('completed: false'), findsOneWidget);
    expect(
      (await (db.select(
        db.dives,
      )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
      'from',
    );
  });

  testWidgets('unchecked privacy conflict is explicitly resolved as remove', (
    tester,
  ) async {
    await pumpHarness(tester);
    await tester.tap(find.text('Target diver'));
    await tester.pumpAndSettle();
    expect(find.text('Private tag'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();

    expect(find.text('completed: true'), findsOneWidget);
    expect(
      (await (db.select(
        db.dives,
      )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
      'to',
    );
    expect(
      await (db.select(
        db.diveTags,
      )..where((l) => l.diveId.equals('dive'))).get(),
      isEmpty,
    );
  });

  testWidgets('checked privacy conflict is explicitly resolved as keep', (
    tester,
  ) async {
    await pumpHarness(tester);
    await tester.tap(find.text('Target diver'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();

    expect(find.text('completed: true'), findsOneWidget);
    expect(
      (await (db.select(
        db.tags,
      )..where((t) => t.id.equals('tag'))).getSingle()).diverId,
      'to',
    );
    expect(
      await (db.select(
        db.diveTags,
      )..where((l) => l.diveId.equals('dive'))).get(),
      hasLength(1),
    );
  });

  testWidgets('move failure shows an error and reports an unsuccessful move', (
    tester,
  ) async {
    await pumpHarness(tester, moveService: _FailingMoveService(db));
    await tester.tap(find.text('Target diver'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();

    expect(find.text('completed: false'), findsOneWidget);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets('conflict kinds use localized labels', (tester) async {
    await pumpHarness(tester, moveService: _AllConflictMoveService(db));
    await tester.tap(find.text('Target diver'));
    await tester.pumpAndSettle();
    for (final label in ['Dive site', 'Trip', 'Buddy', 'Tag']) {
      expect(find.text(label), findsAtLeastNWidgets(1));
    }
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await tester.pump();
    expect(find.text('Dive type'), findsOneWidget);
    expect(find.text('Equipment'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
  });
}

class _FailingMoveService extends DiveMoveService {
  _FailingMoveService(AppDatabase db) : super(database: db);

  @override
  Future<DiveMoveAssessment> assess({
    required List<String> diveIds,
    required String toDiverId,
  }) async => DiveMoveAssessment(
    diveIds: diveIds,
    fromDiverId: 'from',
    toDiverId: toDiverId,
    conflicts: const [
      DiveMoveConflict(
        kind: DiveMoveConflictKind.tag,
        id: 'tag',
        name: 'Private tag',
      ),
    ],
  );

  @override
  Future<DiveMoveResult> move({
    required DiveMoveAssessment assessment,
    required Map<String, DiveMoveResolution> resolutions,
  }) async => throw StateError('simulated move failure');
}

class _AllConflictMoveService extends _FailingMoveService {
  _AllConflictMoveService(super.db);

  @override
  Future<DiveMoveAssessment> assess({
    required List<String> diveIds,
    required String toDiverId,
  }) async => DiveMoveAssessment(
    diveIds: diveIds,
    fromDiverId: 'from',
    toDiverId: toDiverId,
    conflicts: const [
      DiveMoveConflict(
        kind: DiveMoveConflictKind.site,
        id: 'site',
        name: 'Site',
      ),
      DiveMoveConflict(
        kind: DiveMoveConflictKind.trip,
        id: 'trip',
        name: 'Trip',
      ),
      DiveMoveConflict(
        kind: DiveMoveConflictKind.buddy,
        id: 'buddy',
        name: 'Buddy',
      ),
      DiveMoveConflict(kind: DiveMoveConflictKind.tag, id: 'tag', name: 'Tag'),
      DiveMoveConflict(
        kind: DiveMoveConflictKind.diveType,
        id: 'type',
        name: 'Type',
      ),
      DiveMoveConflict(
        kind: DiveMoveConflictKind.equipment,
        id: 'gear',
        name: 'Gear',
      ),
    ],
  );
}

class _Harness extends ConsumerStatefulWidget {
  const _Harness();

  @override
  ConsumerState<_Harness> createState() => _HarnessState();
}

class _HarnessState extends ConsumerState<_Harness> {
  bool? result;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ElevatedButton(
        key: const ValueKey('start-move'),
        onPressed: () async {
          result = await showMoveDivesToDiver(
            context,
            ref,
            diveIds: const ['dive'],
            fromDiverId: 'from',
          );
          setState(() {});
        },
        child: const Text('Move'),
      ),
      Text('completed: ${result ?? false}'),
    ],
  );
}
