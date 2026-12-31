import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart' hide Buddy, Dive;
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/shared/bulk_edit/bulk_membership_editor.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// Bulk edit names each buddy on the selected dives with its name suffix,
/// so two namesakes can be told apart (issue #5795).
void main() {
  late AppDatabase db;
  late DiveRepository dives;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    dives = DiveRepository();
  });
  tearDown(() async => tearDownTestDatabase());

  Future<void> seedBuddy(String id, String name, {String? suffix}) => db
      .into(db.buddies)
      .insert(
        BuddiesCompanion(
          id: Value(id),
          name: Value(name),
          nameSuffix: Value(suffix),
          createdAt: const Value(0),
          updatedAt: const Value(0),
        ),
      );

  BuddyWithRole linkOf(String id, String name) => BuddyWithRole(
    buddy: Buddy(
      id: id,
      name: name,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
    roles: [DiveRole.builtInBuddy()],
  );

  testWidgets('the buddies already on the dives read with their suffix', (
    tester,
  ) async {
    await seedBuddy('b1', 'Ann');
    await seedBuddy('b2', 'Ann', suffix: 'Egypt');
    for (final id in ['d1', 'd2']) {
      await dives.createDive(
        Dive(id: id, dateTime: DateTime(2026, 1, 1), notes: ''),
      );
    }
    await BuddyRepository().bulkAddBuddies(
      ['d1'],
      [linkOf('b1', 'Ann'), linkOf('b2', 'Ann')],
    );

    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testAppInShell(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          diveRepositoryProvider.overrideWithValue(dives),
          diveListNotifierProvider.overrideWith(
            (ref) => DiveListNotifier(dives, ref),
          ),
          customTankPresetsProvider.overrideWith((ref) async => []),
        ],
        child: const BulkDiveEditPage(diveIds: ['d1', 'd2'], embedded: true),
      ),
    );
    await tester.pumpAndSettle();

    final buddiesEditor = find.byType(BulkMembershipEditor);
    expect(
      find.descendant(of: buddiesEditor, matching: find.text('Ann (Egypt)')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: buddiesEditor, matching: find.text('Ann')),
      findsOneWidget,
    );
  });
}
