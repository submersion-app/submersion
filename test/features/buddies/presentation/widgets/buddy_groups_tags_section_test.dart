import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_groups_section.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_tags_section.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_link_providers.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_app.dart';

/// A buddy's groups and tags on the buddy page (issue #5814).
void main() {
  final t = DateTime.utc(2026);

  BuddyGroup group(String id, String name) =>
      BuddyGroup(id: id, diverId: 'd1', name: name, createdAt: t, updatedAt: t);

  Future<void> pump(
    WidgetTester tester, {
    List<BuddyGroup> groups = const [],
    List<Tag> tags = const [],
    Size size = const Size(1024, 800),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupsForBuddyProvider('b1').overrideWith((ref) async => groups),
          tagsForItemProvider((
            scope: TagScope.buddies,
            itemId: 'b1',
          )).overrideWith((ref) async => tags),
        ],
        child: const SingleChildScrollView(
          child: Column(
            children: [
              BuddyGroupsSection(buddyId: 'b1'),
              BuddyTagsSection(buddyId: 'b1'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the groups and tags the buddy has', (tester) async {
    await pump(
      tester,
      groups: [group('g1', 'Ocean Divers staff'), group('g2', 'Club')],
      tags: [Tag(id: 't1', name: 'Instructor', createdAt: t, updatedAt: t)],
    );
    expect(find.text('Groups'), findsOneWidget);
    expect(find.text('Ocean Divers staff'), findsOneWidget);
    expect(find.text('Club'), findsOneWidget);
    expect(find.text('Instructor'), findsOneWidget);
  });

  testWidgets('six groups with long names wrap on a phone', (tester) async {
    await pump(
      tester,
      groups: [
        for (var i = 0; i < 6; i++)
          group('g$i', 'Ocean Divers Cozumel staff and crew number $i'),
      ],
      size: const Size(375, 812),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(ActionChip), findsNWidgets(6));
  });

  testWidgets('a view-only browser names the groups and links to none '
      '(issue #4165)', (tester) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    await pump(tester, groups: [group('g2', 'Club')]);

    expect(find.text('Club'), findsOneWidget);
    expect(find.byType(ActionChip), findsNothing);
  });
}
