import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_bulk_type.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// Change type for selected equipment, on a real database (issue #6234).
void main() {
  late AppDatabase db;
  late EquipmentRepository repository;
  BulkActionOutcome? outcome;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = EquipmentRepository();
    outcome = null;
    await db.customStatement(
      "INSERT INTO equipment (id, name, type, created_at, updated_at) VALUES "
      "('e1', 'Glide 2000', 'other', 0, 0), ('e2', 'Flossen', 'other', 0, 0), "
      "('pc', 'Perdix', 'computer', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dive_computers (id, name, equipment_id, created_at, '
      "updated_at) VALUES ('c1', 'Perdix', 'pc', 0, 0)",
    );
  });

  tearDown(tearDownTestDatabase);

  Future<EquipmentType> typeOf(String id) async =>
      (await repository.getEquipmentById(id))!.type;

  Future<void> open(WidgetTester tester, List<String> ids) async {
    final items = <EquipmentItem>[
      for (final id in ids) (await repository.getEquipmentById(id))!,
    ];
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testAppInShell(
        locale: const Locale('en'),
        overrides: overrides.cast(),
        child: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () async => outcome = await changeEquipmentTypes(
              context,
              ref,
              items: items,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, EquipmentType type) async {
    final row = find.byKey(ValueKey('equipment-type-picker-${type.name}'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  testWidgets('changes every item, says so, and undoes it', (tester) async {
    await open(tester, ['e1', 'e2']);
    expect(find.text('Change type'), findsOneWidget);
    await pick(tester, EquipmentType.fins);

    expect(outcome, BulkActionOutcome.completed);
    expect(await typeOf('e1'), EquipmentType.fins);
    expect(await typeOf('e2'), EquipmentType.fins);
    expect(find.textContaining('2 items'), findsOneWidget);

    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(await typeOf('e1'), EquipmentType.other);
    expect(await typeOf('e2'), EquipmentType.other);
  });

  testWidgets('says that a connected computer kept its type', (tester) async {
    await open(tester, ['e1', 'pc']);
    await pick(tester, EquipmentType.fins);

    expect(await typeOf('pc'), EquipmentType.computer);
    expect(
      find.textContaining(
        '1 connected dive computer or transmitter kept its type',
      ),
      findsOneWidget,
    );
    expect(outcome, BulkActionOutcome.completed);
  });

  testWidgets('keeps the selection when only a connected computer was in it', (
    tester,
  ) async {
    await open(tester, ['pc']);
    await pick(tester, EquipmentType.fins);

    expect(await typeOf('pc'), EquipmentType.computer);
    expect(outcome, BulkActionOutcome.failed);
  });

  testWidgets('offers no Undo when every item had the type', (tester) async {
    await open(tester, ['e1']);
    await pick(tester, EquipmentType.other);

    expect(find.text('Already of type Other'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
    expect(outcome, BulkActionOutcome.failed);
  });

  testWidgets('does not say that a deleted item had the type', (tester) async {
    await open(tester, ['e1', 'e2']);
    await db.customStatement("DELETE FROM equipment WHERE id = 'e2'");
    await pick(tester, EquipmentType.other);

    expect(find.textContaining('Already of type'), findsNothing);
    expect(find.text('1 item could not be retyped'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
    expect(outcome, BulkActionOutcome.failed);
  });

  testWidgets('closing the picker changes nothing', (tester) async {
    await open(tester, ['e1']);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(outcome, BulkActionOutcome.cancelled);
    expect(await typeOf('e1'), EquipmentType.other);
  });

  testWidgets('keeps the selection when nothing could be written', (
    tester,
  ) async {
    await db.customStatement(
      'CREATE TRIGGER refuse BEFORE UPDATE ON equipment '
      "BEGIN SELECT RAISE(ABORT, 'refused'); END",
    );
    await open(tester, ['e1', 'e2']);
    await pick(tester, EquipmentType.fins);

    expect(outcome, BulkActionOutcome.failed);
    expect(await typeOf('e1'), EquipmentType.other);
    expect(find.byType(SnackBarAction), findsNothing);
  });
}
