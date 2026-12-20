import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/pages/buddy_group_edit_page.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import 'package:submersion/shared/widgets/app_bar_text_action.dart';

import '../../../../helpers/test_app.dart';
import '../fake_buddy_group_repository.dart';

/// Creating, editing and deleting a buddy group (issue #5814).
void main() {
  final t = DateTime.utc(2026);
  final buddies = [
    Buddy(id: 'b1', name: 'Maria Lopez', createdAt: t, updatedAt: t),
    Buddy(id: 'b2', name: 'Javier Ruiz', createdAt: t, updatedAt: t),
    Buddy(id: 'b3', name: 'Sam Keller', createdAt: t, updatedAt: t),
    Buddy(
      id: 'b4',
      name: 'Maria Lopez',
      nameSuffix: 'Cozumel',
      createdAt: t,
      updatedAt: t,
    ),
  ];
  final center = DiveCenter(
    id: 'c1',
    name: 'Ocean Divers Cozumel',
    createdAt: t,
    updatedAt: t,
  );

  BuddyGroup stored(
    String id,
    String name, {
    String? centerId,
    List<String> members = const [],
  }) => BuddyGroup(
    id: id,
    diverId: 'd1',
    name: name,
    diveCenterId: centerId,
    memberIds: members,
    createdAt: t,
    updatedAt: t,
  );

  Future<FakeBuddyGroupRepository> pump(
    WidgetTester tester, {
    String? groupId,
    List<BuddyGroup> groups = const [],
  }) async {
    final repository = FakeBuddyGroupRepository(groups);
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupRepositoryProvider.overrideWithValue(repository),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          allBuddiesProvider.overrideWith((ref) async => buddies),
          allDiveCentersProvider.overrideWith((ref) async => [center]),
        ],
        child: BuddyGroupEditPage(groupId: groupId),
      ),
    );
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('a new group with a name and two members saves', (tester) async {
    final repository = await pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey('buddy-group-name')),
      'Ocean Divers staff',
    );
    await tester.tap(find.text('Add members'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maria Lopez'));
    await tester.tap(find.text('Javier Ruiz'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Maria Lopez'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final group = repository.all.single;
    expect(group.name, 'Ocean Divers staff');
    expect(group.memberIds.toSet(), {'b1', 'b2'});
  });

  testWidgets('a group with no name is not saved', (tester) async {
    final repository = await pump(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(repository.all, isEmpty);
  });

  testWidgets('a duplicate name warns and still saves', (tester) async {
    final repository = await pump(tester, groups: [stored('g1', 'Club')]);
    await tester.enterText(
      find.byKey(const ValueKey('buddy-group-name')),
      'club ',
    );
    await tester.pumpAndSettle();
    expect(find.text('Another group has this name'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repository.all, hasLength(2));
  });

  testWidgets('an existing group shows its centre, which can be cleared', (
    tester,
  ) async {
    final repository = await pump(
      tester,
      groupId: 'g1',
      groups: [
        stored('g1', 'Staff', centerId: 'c1', members: ['b1']),
      ],
    );
    expect(find.text('Ocean Divers Cozumel'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('buddy-group-clear-center')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final group = repository.all.single;
    expect(group.diveCenterId, isNull);
    expect(group.memberIds, ['b1']);
  });

  testWidgets('removing a member chip removes them on save', (tester) async {
    final repository = await pump(
      tester,
      groupId: 'g1',
      groups: [
        stored('g1', 'Club', members: ['b1', 'b2']),
      ],
    );
    await tester.tap(find.byTooltip('Remove Maria Lopez'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repository.all.single.memberIds, ['b2']);
  });

  // Two buddies with one name are told apart by the suffix, as every other
  // buddy list does (issue #5795).
  testWidgets('member chips show a name suffix', (tester) async {
    await pump(
      tester,
      groupId: 'g1',
      groups: [
        stored('g1', 'Club', members: ['b1', 'b4']),
      ],
    );
    expect(find.text('Maria Lopez'), findsOneWidget);
    expect(find.text('Maria Lopez (Cozumel)'), findsOneWidget);
    await tester.tap(find.text('Add members'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(CheckboxListTile, 'Maria Lopez (Cozumel)'),
      findsOneWidget,
    );
  });

  testWidgets('delete asks first and says the buddies stay', (tester) async {
    final repository = await pump(
      tester,
      groupId: 'g1',
      groups: [
        stored('g1', 'Club', members: ['b1']),
      ],
    );
    await tester.tap(find.byTooltip('Delete group'));
    await tester.pumpAndSettle();
    expect(find.textContaining('The buddies stay'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(repository.all, isEmpty);
  });

  testWidgets('a long name and many members fit a phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    await pump(
      tester,
      groupId: 'g1',
      groups: [
        stored(
          'g1',
          'Ocean Divers Cozumel staff and the Tuesday night drift crew',
          members: ['b1', 'b2', 'b3'],
        ),
      ],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a group that no longer exists is not saved as a new one', (
    tester,
  ) async {
    final repository = await pump(tester, groupId: 'gone');
    expect(find.text('This group no longer exists'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    expect(repository.all, isEmpty);
  });

  testWidgets('tapping Save twice makes one group', (tester) async {
    final repository = await pump(tester);
    repository.createDelay = const Duration(milliseconds: 200);
    await tester.enterText(
      find.byKey(const ValueKey('buddy-group-name')),
      'Club',
    );
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byType(AppBarTextAction), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repository.all, hasLength(1));
  });

  testWidgets('a failed save says so and keeps the page', (tester) async {
    final repository = await pump(tester);
    repository.failWrites = true;
    await tester.enterText(
      find.byKey(const ValueKey('buddy-group-name')),
      'Club',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text("Couldn't save the group"), findsOneWidget);
    expect(find.byKey(const ValueKey('buddy-group-name')), findsOneWidget);
  });

  testWidgets('the name stops at 100 characters', (tester) async {
    await pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey('buddy-group-name')),
      'x' * 150,
    );
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('buddy-group-name')),
    );
    expect(field.controller!.text, hasLength(100));
  });

  testWidgets("another profile's group does not open for editing", (
    tester,
  ) async {
    await pump(
      tester,
      groupId: 'theirs',
      groups: [
        BuddyGroup(
          id: 'theirs',
          diverId: 'd2',
          name: 'Private',
          createdAt: t,
          updatedAt: t,
        ),
      ],
    );
    expect(find.text('Private'), findsNothing);
    expect(find.text('This group no longer exists'), findsOneWidget);
  });

  testWidgets('a member added elsewhere meanwhile survives a save', (
    tester,
  ) async {
    final repository = await pump(
      tester,
      groupId: 'g1',
      groups: [
        stored('g1', 'Club', members: ['b1']),
      ],
    );
    // A sync adds Sam while the page is open.
    await repository.addBuddyToGroup('g1', 'b3');
    await tester.enterText(
      find.byKey(const ValueKey('buddy-group-name')),
      'Thursday club',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repository.all.single.memberIds.toSet(), {'b1', 'b3'});
  });

  testWidgets('leaving with unsaved edits asks first', (tester) async {
    final repository = FakeBuddyGroupRepository();
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupRepositoryProvider.overrideWithValue(repository),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          allBuddiesProvider.overrideWith((ref) async => buddies),
          allDiveCentersProvider.overrideWith((ref) async => [center]),
        ],
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const BuddyGroupEditPage(),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('buddy-group-name')),
      'Club',
    );
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(repository.all, isEmpty);
  });
}
