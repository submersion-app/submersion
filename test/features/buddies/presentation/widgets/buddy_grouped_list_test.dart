import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_grouping_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_group_empty_hint.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_grouped_list.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/providers/tag_link_providers.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/keyboard_navigation_contract.dart';
import '../../../../helpers/test_app.dart';

/// The Buddies list grouped by buddy group or tag (issue #5814).
void main() {
  final t = DateTime.utc(2026);

  BuddyWithDiveCount entry(String id) => BuddyWithDiveCount(
    buddy: Buddy(id: id, name: id, createdAt: t, updatedAt: t),
    diveCount: 0,
  );

  BuddyGroup group(String id, String name, {String? center}) => BuddyGroup(
    id: id,
    diverId: 'd1',
    name: name,
    diveCenterId: center,
    createdAt: t,
    updatedAt: t,
  );

  final sorted = [entry('Ana'), entry('Bo'), entry('Cy')];

  Future<List<String>> pump(
    WidgetTester tester, {
    BuddyGroupBy by = BuddyGroupBy.group,
    List<BuddyGroup> groups = const [],
    Map<String, Set<String>> membership = const {},
    Map<String, List<Tag>> tags = const {},
    ScrollController? controller,
    Future<void> Function()? onRefresh,
  }) async {
    final built = <String>[];
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupByProvider.overrideWithValue(by),
          buddyGroupsProvider.overrideWith((ref) async => groups),
          buddyGroupMembershipProvider.overrideWith((ref) async => membership),
          tagsByItemProvider(
            TagScope.buddies,
          ).overrideWith((ref) async => tags),
        ],
        child: BuddyGroupedList(
          sorted: sorted,
          currentBuddyId: null,
          onMove: (_) {},
          onActivate: (_, _) {},
          controller: controller,
          onRefresh: onRefresh ?? () async {},
          tileBuilder: (context, e, _) {
            built.add(e.buddy.id);
            return ListTile(title: Text('tile ${e.buddy.id}'));
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return built;
  }

  testWidgets('headers show the group, a shop icon and the count', (
    tester,
  ) async {
    await pump(
      tester,
      groups: [
        group('g1', 'Club'),
        group('g2', 'Staff', center: 'c1'),
      ],
      membership: {
        'Ana': {'g1', 'g2'},
        'Bo': {'g1'},
      },
    );
    expect(find.text('Club'), findsOneWidget);
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('2 buddies'), findsOneWidget);
    expect(find.text('No group'), findsOneWidget);
    expect(find.byIcon(Icons.storefront_outlined), findsOneWidget);
  });

  testWidgets(
    'grouped list gives a buddy in two groups unique row keys and one entry',
    (tester) async {
      await pump(
        tester,
        groups: [group('g1', 'Club'), group('g2', 'Staff')],
        membership: {
          'Ana': {'g1', 'g2'},
        },
      );
      expect(find.text('tile Ana'), findsNWidgets(2));
      final navigator = tester.widget<KeyboardListNavigator>(
        find.byType(KeyboardListNavigator),
      );
      expect(navigator.keys.toSet(), hasLength(navigator.keys.length));
      // Four rows and the three headers (Club, Staff, No group).
      expect(navigator.keys, hasLength(7));
    },
  );

  testWidgets('a few buddies that fit the screen can be pulled to refresh', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var refreshes = 0;
    await pump(
      tester,
      groups: [group('g1', 'Club')],
      controller: controller,
      onRefresh: () async => refreshes++,
    );
    await tester.fling(find.text('tile Ana'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(refreshes, 1);
  });

  testWidgets('tapping a header folds it and tapping again opens it', (
    tester,
  ) async {
    await pump(
      tester,
      groups: [group('g1', 'Club')],
      membership: {
        'Ana': {'g1'},
      },
    );
    expect(find.text('tile Ana'), findsOneWidget);
    await tester.tap(find.text('Club'));
    await tester.pumpAndSettle();
    expect(find.text('tile Ana'), findsNothing);
    expect(find.text('1 buddy'), findsOneWidget);
    await tester.tap(find.text('Club'));
    await tester.pumpAndSettle();
    expect(find.text('tile Ana'), findsOneWidget);
  });

  testWidgets('grouping by tag shows each tag and those with none', (
    tester,
  ) async {
    final instructor = Tag(
      id: 't1',
      name: 'Instructor',
      createdAt: t,
      updatedAt: t,
    );
    await pump(
      tester,
      by: BuddyGroupBy.tag,
      tags: {
        'Bo': [instructor],
      },
    );
    expect(find.text('Instructor'), findsOneWidget);
    expect(find.text('No tags'), findsOneWidget);
  });

  testWidgets('with no groups the hint offers to manage them', (tester) async {
    await pump(tester);
    expect(find.byType(BuddyGroupEmptyHint), findsOneWidget);
    expect(find.text('Manage groups'), findsOneWidget);
    expect(find.text('No group'), findsOneWidget);
  });

  testWidgets('a view-only browser offers no groups to manage (issue #4165)', (
    tester,
  ) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    await pump(tester);
    expect(find.text('No group'), findsOneWidget);
    expect(find.byType(BuddyGroupEmptyHint), findsNothing);
    expect(find.text('Manage groups'), findsNothing);
  });

  testWidgets('the keyboard walks past a buddy shown in two groups', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1000);
    addTearDown(tester.view.reset);
    useDesktopFocusHighlighting();
    final moves = <String>[];
    String? current;
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupByProvider.overrideWithValue(BuddyGroupBy.group),
          buddyGroupsProvider.overrideWith(
            (ref) async => [group('g1', 'Club'), group('g2', 'Staff')],
          ),
          buddyGroupMembershipProvider.overrideWith(
            (ref) async => {
              'Ana': {'g1', 'g2'},
              'Bo': {'g1'},
            },
          ),
          tagsByItemProvider(
            TagScope.buddies,
          ).overrideWith((ref) async => const <String, List<Tag>>{}),
        ],
        child: StatefulBuilder(
          builder: (context, setState) => BuddyGroupedList(
            sorted: sorted,
            currentBuddyId: current,
            onMove: (id) => setState(() {
              moves.add(id);
              current = id;
            }),
            onActivate: (_, _) {},
            onRefresh: () async {},
            tileBuilder: (context, e, _) => ListTile(
              title: Text('tile ${e.buddy.id}'),
              onTap: () => setState(() => current = e.buddy.id),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await clickWithMouse(tester, find.text('tile Ana').first);
    // Bo, the Staff header, Ana, the No group header, Cy: headers are stops
    // of their own and move no buddy.
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(moves, ['Bo', 'Ana', 'Cy']);
  });

  testWidgets('Left folds the section, Right and Enter open it again', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1000);
    addTearDown(tester.view.reset);
    useDesktopFocusHighlighting();
    await tester.pumpWidget(
      testApp(
        overrides: [
          buddyGroupByProvider.overrideWithValue(BuddyGroupBy.group),
          buddyGroupsProvider.overrideWith(
            (ref) async => [group('g1', 'Club')],
          ),
          buddyGroupMembershipProvider.overrideWith(
            (ref) async => {
              'Ana': {'g1'},
              'Bo': {'g1'},
            },
          ),
          tagsByItemProvider(
            TagScope.buddies,
          ).overrideWith((ref) async => const <String, List<Tag>>{}),
        ],
        child: BuddyGroupedList(
          sorted: sorted,
          currentBuddyId: null,
          onMove: (_) {},
          onActivate: (_, _) {},
          onRefresh: () async {},
          tileBuilder: (context, e, _) =>
              ListTile(title: Text('tile ${e.buddy.id}')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await clickWithMouse(tester, find.text('tile Bo'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('tile Ana'), findsNothing);
    expect(find.text('tile Bo'), findsNothing);
    // The cursor sits on the folded header: Right opens it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('tile Bo'), findsOneWidget);
    // Up from the first row reaches the header; Enter folds and opens it.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('tile Bo'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('tile Bo'), findsOneWidget);
  });
}
