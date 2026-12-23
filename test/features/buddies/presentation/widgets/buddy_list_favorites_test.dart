import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_badge.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_content.dart';
import 'package:submersion/features/buddies/presentation/widgets/dense_buddy_list_tile.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/select_items_menu.dart';
import '../../../../helpers/test_app.dart';
import '../../helpers/fake_buddy_list_notifier.dart';

/// Favourites in the Buddies list: their heading, a row that keeps its
/// place when its favourite changes, and the selection bar's action
/// (issue #6081).
void main() {
  final l = AppLocalizationsEn();
  final now = DateTime.utc(2026);

  BuddyWithDiveCount buddy(String id, {bool favorite = false}) =>
      BuddyWithDiveCount(
        buddy: Buddy(
          id: id,
          name: id,
          isFavorite: favorite,
          createdAt: now,
          updatedAt: now,
        ),
        diveCount: 0,
      );

  final buddiesProvider = StateProvider<List<BuddyWithDiveCount>>(
    (ref) => [
      buddy('Ann', favorite: true),
      buddy('Bo'),
      buddy('Cy'),
      buddy('Dee'),
    ],
  );

  final sortProvider = StateProvider<SortState<BuddySortField>>(
    (ref) => const SortState(
      field: BuddySortField.name,
      direction: SortDirection.descending,
    ),
  );

  /// Turns the list's order around, as the sort sheet does.
  void reverse(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byType(BuddyListContent)),
      ).read(sortProvider.notifier).state = const SortState(
        field: BuddySortField.name,
        direction: SortDirection.ascending,
      );

  Future<List<Override>> overrides(FakeBuddyListNotifier notifier) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      currentDiverIdProvider.overrideWith(
        (ref) => MockCurrentDiverIdNotifier(),
      ),
      allBuddiesWithDiveCountProvider.overrideWith(
        (ref) async => ref.watch(buddiesProvider),
      ),
      buddyListNotifierProvider.overrideWith((ref) => notifier),
      buddySortProvider.overrideWith((ref) => ref.watch(sortProvider)),
      buddyListViewModeProvider.overrideWith((ref) => ListViewMode.dense),
      diveRoleMapProvider.overrideWith((ref) async => <String, DiveRole>{}),
    ];
  }

  Future<FakeBuddyListNotifier> pumpList(
    WidgetTester tester, {
    String? selectedId,
  }) async {
    final notifier = FakeBuddyListNotifier();
    await tester.pumpWidget(
      testApp(
        overrides: await overrides(notifier),
        child: BuddyListContent(selectedId: selectedId),
      ),
    );
    await tester.pumpAndSettle();
    return notifier;
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(BuddyListContent)));

  void setFavorites(WidgetTester tester, Set<String> favorites) {
    containerOf(tester).read(buddiesProvider.notifier).state = [
      for (final id in ['Ann', 'Bo', 'Cy', 'Dee'])
        buddy(id, favorite: favorites.contains(id)),
    ];
  }

  /// The rows and headings from the top down.
  List<String> layout(WidgetTester tester) {
    final favorites = find.text(l.diveLog_filterChip_favorites);
    final all = find.text(l.buddies_picker_allBuddies);
    final tops = <String, double>{
      for (final tile in find.byType(DenseBuddyListTile).evaluate())
        (tile.widget as DenseBuddyListTile).buddy.name: tester
            .getTopLeft(find.byWidget(tile.widget))
            .dy,
      if (favorites.evaluate().isNotEmpty)
        '# Favorites': tester.getTopLeft(favorites).dy,
      if (all.evaluate().isNotEmpty) '# All': tester.getTopLeft(all).dy,
    };
    return tops.keys.toList()..sort((a, b) => tops[a]!.compareTo(tops[b]!));
  }

  Set<String> starred(WidgetTester tester) => {
    for (final tile in tester.widgetList<DenseBuddyListTile>(
      find.ancestor(
        of: find.byType(BuddyFavoriteBadge),
        matching: find.byType(DenseBuddyListTile),
      ),
    ))
      if (tile.buddy.isFavorite) tile.buddy.name,
  };

  group('headings', () {
    testWidgets('favourites and the rest are each under a heading', (
      tester,
    ) async {
      await pumpList(tester);

      expect(layout(tester), [
        '# Favorites',
        'Ann',
        '# All',
        'Bo',
        'Cy',
        'Dee',
      ]);
    });

    testWidgets('a list of favourites alone has only their heading', (
      tester,
    ) async {
      await pumpList(tester);
      setFavorites(tester, {'Ann', 'Bo', 'Cy', 'Dee'});
      await tester.pumpAndSettle();
      // Sorting starts the list afresh.
      reverse(tester);
      await tester.pumpAndSettle();

      expect(layout(tester), ['# Favorites', 'Dee', 'Cy', 'Bo', 'Ann']);
    });

    testWidgets('a list with no favourite has no headings', (tester) async {
      await pumpList(tester);
      setFavorites(tester, {});
      await tester.pumpAndSettle();
      // Sorting starts the list afresh.
      reverse(tester);
      await tester.pumpAndSettle();

      expect(layout(tester), ['Dee', 'Cy', 'Bo', 'Ann']);
    });
  });

  group('a favourite changed while the list shows', () {
    testWidgets('stars the row where it is', (tester) async {
      await pumpList(tester);
      setFavorites(tester, {'Ann', 'Dee'});
      await tester.pumpAndSettle();

      expect(layout(tester), [
        '# Favorites',
        'Ann',
        '# All',
        'Bo',
        'Cy',
        'Dee',
      ]);
      expect(starred(tester), {'Ann', 'Dee'});
    });

    testWidgets('unstars the row where it is', (tester) async {
      await pumpList(tester);
      setFavorites(tester, {});
      await tester.pumpAndSettle();

      expect(layout(tester), [
        '# Favorites',
        'Ann',
        '# All',
        'Bo',
        'Cy',
        'Dee',
      ]);
      expect(starred(tester), isEmpty);
    });

    testWidgets('moves it once the diver sorts the list', (tester) async {
      await pumpList(tester);
      setFavorites(tester, {'Ann', 'Dee'});
      await tester.pumpAndSettle();
      reverse(tester);
      await tester.pumpAndSettle();

      expect(layout(tester), [
        '# Favorites',
        'Dee',
        'Ann',
        '# All',
        'Cy',
        'Bo',
      ]);
    });

    testWidgets('moves it once the diver pulls to refresh', (tester) async {
      await pumpList(tester);
      setFavorites(tester, {'Ann', 'Dee'});
      await tester.pumpAndSettle();
      await tester.fling(find.text('Bo'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(layout(tester), [
        '# Favorites',
        'Ann',
        'Dee',
        '# All',
        'Bo',
        'Cy',
      ]);
    });

    testWidgets('moves it once the list is opened again', (tester) async {
      final notifier = FakeBuddyListNotifier();
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        testApp(
          overrides: await overrides(notifier),
          child: ValueListenableBuilder(
            valueListenable: shown,
            builder: (_, show, _) =>
                show ? const BuddyListContent() : const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      setFavorites(tester, {'Ann', 'Dee'});
      await tester.pumpAndSettle();
      shown.value = false;
      await tester.pumpAndSettle();
      shown.value = true;
      await tester.pumpAndSettle();

      expect(layout(tester), [
        '# Favorites',
        'Ann',
        'Dee',
        '# All',
        'Bo',
        'Cy',
      ]);
    });

    // Every way back to a list that another page covered: the page closed, a
    // tap on Buddies in the navigation bar, and a page the list did not open
    // itself, such as one from a search.
    for (final (way, open, back)
        in <
          (
            String,
            Future<void> Function(WidgetTester, GoRouter),
            void Function(GoRouter),
          )
        >[
          (
            'closing their page',
            (tester, _) => tester.tap(find.text('Dee')),
            (router) => router.pop(),
          ),
          (
            'the navigation bar',
            (tester, _) => tester.tap(find.text('Dee')),
            (router) => router.go('/buddies'),
          ),
          (
            'a page opened from elsewhere',
            (_, router) async => unawaited(router.push('/buddies/Dee')),
            (router) => router.pop(),
          ),
        ]) {
      testWidgets('moves it when the diver comes back by $way', (tester) async {
        final notifier = FakeBuddyListNotifier();
        final router = GoRouter(
          initialLocation: '/buddies',
          routes: [
            GoRoute(
              path: '/buddies',
              builder: (_, _) => const BuddyListContent(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (_, _) => const Scaffold(body: Text('page')),
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          testAppRouter(router: router, overrides: await overrides(notifier)),
        );
        await tester.pumpAndSettle();
        final container = containerOf(tester);
        await open(tester, router);
        await tester.pumpAndSettle();
        expect(find.text('page'), findsOneWidget);
        container.read(buddiesProvider.notifier).state = [
          buddy('Ann', favorite: true),
          buddy('Bo'),
          buddy('Cy'),
          buddy('Dee', favorite: true),
        ];
        back(router);
        await tester.pumpAndSettle();

        expect(find.text('page'), findsNothing);
        expect(layout(tester), [
          '# Favorites',
          'Ann',
          'Dee',
          '# All',
          'Bo',
          'Cy',
        ]);
      });
    }

    testWidgets('leaves it under a dialog', (tester) async {
      await pumpList(tester);
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(BuddyListContent)),
          builder: (_) => const Dialog(child: Text('dialog')),
        ),
      );
      await tester.pumpAndSettle();
      setFavorites(tester, {'Ann', 'Dee'});
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('dialog'))).pop();
      await tester.pumpAndSettle();

      expect(layout(tester), [
        '# Favorites',
        'Ann',
        '# All',
        'Bo',
        'Cy',
        'Dee',
      ]);
    });
  });

  testWidgets('a heading is read on its own, not as part of the row under it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpList(tester);

    for (final label in [
      l.diveLog_filterChip_favorites,
      l.buddies_picker_allBuddies,
    ]) {
      expect(
        tester.getSemantics(find.text(label)),
        isSemantics(label: label, isHeader: true, isButton: false),
      );
    }
    semantics.dispose();
  });

  testWidgets('Home brings back the first favourite with its heading', (
    tester,
  ) async {
    await pumpList(tester);
    containerOf(tester).read(buddiesProvider.notifier).state = [
      buddy('Ann', favorite: true),
      for (var i = 0; i < 80; i++) buddy('B${i.toString().padLeft(2, '0')}'),
    ];
    await tester.pumpAndSettle();
    final heading = find.text(l.diveLog_filterChip_favorites).hitTestable();
    expect(heading, findsOneWidget);

    // A click gives the list the keyboard, held here so it opens no page.
    final press = await tester.startGesture(tester.getCenter(find.text('Ann')));
    await press.cancel();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(heading, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();

    expect(find.text('Ann').hitTestable(), findsOneWidget);
    expect(heading, findsOneWidget);
  });

  testWidgets('scrolls to where the open buddy is drawn, not to its place in '
      'the stored order', (tester) async {
    final notifier = FakeBuddyListNotifier();
    final selected = ValueNotifier<String?>(null);
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      testApp(
        overrides: await overrides(notifier),
        child: ValueListenableBuilder(
          valueListenable: selected,
          builder: (_, id, _) => BuddyListContent(selectedId: id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Stored last, drawn first: the one favourite of a long list.
    containerOf(tester).read(buddiesProvider.notifier).state = [
      for (var i = 0; i < 80; i++) buddy('B${i.toString().padLeft(2, '0')}'),
      buddy('Zed', favorite: true),
    ];
    await tester.pumpAndSettle();

    selected.value = 'Zed';
    await tester.pumpAndSettle();

    expect(find.text('Zed'), findsOneWidget);
  });

  group('the selection bar', () {
    Future<void> select(WidgetTester tester, List<String> names) async {
      await enterSelectionViaMenu(tester);
      for (final name in names) {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('makes every checked buddy a favourite', (tester) async {
      final notifier = await pumpList(tester);
      await select(tester, ['Ann', 'Bo', 'Cy']);
      expect(find.byTooltip(l.diveLog_detail_tooltip_addToFavorites), findsOne);
      await tapSelectionAction(tester, 'favorite');
      await tester.pumpAndSettle();

      expect(notifier.bulkFavoriteWrites, hasLength(1));
      expect(notifier.bulkFavoriteWrites.single.$1.toSet(), {
        'Ann',
        'Bo',
        'Cy',
      });
      expect(notifier.bulkFavoriteWrites.single.$2, isTrue);
      expect(
        find.byType(Checkbox),
        findsNothing,
        reason: 'the action ran, so selection mode ends',
      );
    });

    testWidgets('offers to remove when every checked buddy is a favourite', (
      tester,
    ) async {
      final notifier = await pumpList(tester);
      await select(tester, ['Ann']);
      expect(
        find.byTooltip(l.diveLog_detail_tooltip_removeFromFavorites),
        findsOne,
      );
      await tapSelectionAction(tester, 'favorite');
      await tester.pumpAndSettle();

      expect(notifier.bulkFavoriteWrites.single.$1, ['Ann']);
      expect(notifier.bulkFavoriteWrites.single.$2, isFalse);
    });

    testWidgets('a failed write says so and keeps the selection', (
      tester,
    ) async {
      final notifier = await pumpList(tester);
      notifier.favoriteError = StateError('disk full');
      await select(tester, ['Bo']);
      expect(find.byTooltip(l.diveLog_detail_tooltip_addToFavorites), findsOne);
      await tapSelectionAction(tester, 'favorite');
      await tester.pumpAndSettle();

      expect(find.text(l.recordEdit_saveFailed), findsOneWidget);
      expect(find.byType(Checkbox), findsWidgets);
    });
  });
}
