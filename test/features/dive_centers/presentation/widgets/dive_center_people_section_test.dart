import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_people_section.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_app.dart';
import '../../../buddies/presentation/fake_buddy_group_repository.dart';

/// A dive centre's people: the members of the buddy groups linked to it
/// (issue #5814).
void main() {
  final t = DateTime.utc(2026);

  BuddyGroup group(
    String id,
    String name,
    List<String> members, {
    String diverId = 'd1',
    String? center = 'c1',
  }) => BuddyGroup(
    id: id,
    diverId: diverId,
    name: name,
    diveCenterId: center,
    memberIds: members,
    createdAt: t,
    updatedAt: t,
  );

  Future<void> pump(
    WidgetTester tester,
    List<BuddyGroup> groups, {
    int buddyCount = 4,
    Map<int, String> suffixes = const {},
    Size size = const Size(1024, 800),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupRepositoryProvider.overrideWithValue(
            FakeBuddyGroupRepository(groups),
          ),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          allBuddiesProvider.overrideWith(
            (ref) async => [
              for (var i = 0; i < buddyCount; i++)
                Buddy(
                  id: 'b$i',
                  name: 'Buddy $i',
                  nameSuffix: suffixes[i],
                  createdAt: t,
                  updatedAt: t,
                ),
            ],
          ),
        ],
        child: const SingleChildScrollView(
          child: DiveCenterPeopleSection(centerId: 'c1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('hidden when no group links the centre', (tester) async {
    await pump(tester, [
      group('g1', 'Club', ['b0'], center: null),
    ]);
    expect(find.text('People'), findsNothing);
  });

  testWidgets('one linked group lists its members without a subheading', (
    tester,
  ) async {
    await pump(tester, [
      group('g1', 'Ocean Divers staff', ['b1', 'b0']),
    ]);
    expect(find.text('People'), findsOneWidget);
    expect(find.text('Buddy 0'), findsOneWidget);
    expect(find.text('Buddy 1'), findsOneWidget);
    expect(find.text('Ocean Divers staff'), findsNothing);
  });

  testWidgets('three linked groups each get a subheading and all members', (
    tester,
  ) async {
    await pump(tester, [
      group('g1', 'Staff', ['b0', 'b1']),
      group('g2', 'Tuesday crew', ['b1', 'b2']),
      group('g3', 'Instructors', ['b3']),
    ]);
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Tuesday crew'), findsOneWidget);
    expect(find.text('Instructors'), findsOneWidget);
    // In two of the shop's groups: listed under both.
    expect(find.text('Buddy 1'), findsNWidgets(2));
  });

  testWidgets('a name suffix shows after the name (issue #5795)', (
    tester,
  ) async {
    await pump(
      tester,
      [
        group('g1', 'Staff', ['b0']),
      ],
      suffixes: {0: 'Boat crew'},
    );
    expect(find.text('Buddy 0 (Boat crew)'), findsOneWidget);
  });

  testWidgets("people section ignores another profile's group", (tester) async {
    await pump(tester, [
      group('g1', 'Theirs', ['b0'], diverId: 'd2'),
    ]);
    expect(find.text('People'), findsNothing);
    expect(find.text('Buddy 0'), findsNothing);
  });

  testWidgets('eighty members fit a phone', (tester) async {
    await pump(
      tester,
      [
        group('g1', 'Staff', [for (var i = 0; i < 80; i++) 'b$i']),
      ],
      buddyCount: 80,
      size: const Size(375, 812),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a view-only browser names the groups and links to none '
      '(issue #4165)', (tester) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    await pump(tester, [
      group('g1', 'Staff', ['b0']),
    ]);
    expect(find.text('Buddy 0'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);

    await pump(tester, [
      group('g1', 'Staff', ['b0']),
      group('g2', 'Tuesday crew', ['b1']),
    ]);
    final heading = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Staff'),
    );
    expect(heading.onTap, isNull);
    expect(heading.trailing, isNull);
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Buddy 0')).onTap,
      isNotNull,
    );
  });
}
