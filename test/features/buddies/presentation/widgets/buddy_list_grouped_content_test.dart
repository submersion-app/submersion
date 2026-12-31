import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/services/buddy_list_grouping.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_group_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_grouping_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_grouped_list.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_content.dart';
import 'package:submersion/features/buddies/presentation/widgets/dense_buddy_list_tile.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/select_items_menu.dart';
import '../../../../helpers/test_app.dart';

/// The Buddies list hands off to the grouped list when grouped, except in
/// table mode (issue #5814), and a buddy shown under two groups is one
/// buddy to selection.
void main() {
  final now = DateTime.utc(2026);

  BuddyWithDiveCount entry(String id) => BuddyWithDiveCount(
    buddy: Buddy(id: id, name: id, createdAt: now, updatedAt: now),
    diveCount: 0,
  );

  BuddyGroup group(String id, String name) => BuddyGroup(
    id: id,
    diverId: 'd1',
    name: name,
    createdAt: now,
    updatedAt: now,
  );

  Future<void> pump(
    WidgetTester tester, {
    ListViewMode mode = ListViewMode.dense,
    BuddyGroupBy by = BuddyGroupBy.group,
    List<String> buddies = const ['Ana', 'Bo'],
    Map<String, Set<String>> membership = const {
      'Ana': {'g1', 'g2'},
    },
    String? highlighted,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      testApp(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          allBuddiesWithDiveCountProvider.overrideWith(
            (ref) => [for (final id in buddies) entry(id)],
          ),
          buddyListViewModeProvider.overrideWith((ref) => mode),
          diveRoleMapProvider.overrideWith((ref) async => <String, DiveRole>{}),
          buddyGroupByProvider.overrideWithValue(by),
          buddyGroupsProvider.overrideWith(
            (ref) async => [group('g1', 'Club'), group('g2', 'Staff')],
          ),
          buddyGroupMembershipProvider.overrideWith((ref) async => membership),
          highlightedBuddyIdProvider.overrideWith((ref) => highlighted),
        ],
        child: const BuddyListContent(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('grouping by group shows the grouped list', (tester) async {
    await pump(tester);
    expect(find.byType(BuddyGroupedList), findsOneWidget);
    expect(find.text('Club'), findsOneWidget);
    expect(find.byType(DenseBuddyListTile), findsNWidgets(3));
  });

  testWidgets('no grouping keeps the flat list', (tester) async {
    await pump(tester, by: BuddyGroupBy.none);
    expect(find.byType(BuddyGroupedList), findsNothing);
    expect(find.byType(DenseBuddyListTile), findsNWidgets(2));
  });

  testWidgets(
    'grouped list gives a buddy in two groups unique row keys and one selection',
    (tester) async {
      await pump(tester);
      await enterSelectionViaMenu(tester);
      await tester.tap(find.byType(DenseBuddyListTile).first);
      await tester.pumpAndSettle();
      final checked = tester
          .widgetList<DenseBuddyListTile>(find.byType(DenseBuddyListTile))
          .where((t) => t.isChecked)
          .map((t) => t.buddy.id)
          .toList();
      expect(checked, ['Ana', 'Ana']);
      expect(find.text('1 selected'), findsOneWidget);
    },
  );

  testWidgets('a shift-click range follows the grouped order', (tester) async {
    // Flat order Ana, Bo, Cy; grouped: Club holds Ana and Cy, Bo is in none.
    await pump(
      tester,
      buddies: const ['Ana', 'Bo', 'Cy'],
      membership: const {
        'Ana': {'g1'},
        'Cy': {'g1'},
      },
      highlighted: 'Ana',
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Cy'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final checked = {
      for (final t in tester.widgetList<DenseBuddyListTile>(
        find.byType(DenseBuddyListTile),
      ))
        if (t.isChecked) t.buddy.id,
    };
    expect(checked, {'Ana', 'Cy'});
  });

  testWidgets('a range within a later section ignores the earlier one', (
    tester,
  ) async {
    // Club holds Ana and Bo; Staff holds Ana and Zoe.
    await pump(
      tester,
      buddies: const ['Ana', 'Bo', 'Zoe'],
      membership: const {
        'Ana': {'g1', 'g2'},
        'Bo': {'g1'},
        'Zoe': {'g2'},
      },
      highlighted: 'Ana',
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Zoe'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final checked = {
      for (final t in tester.widgetList<DenseBuddyListTile>(
        find.byType(DenseBuddyListTile),
      ))
        if (t.isChecked) t.buddy.id,
    };
    expect(checked, {'Ana', 'Zoe'});
  });
}
