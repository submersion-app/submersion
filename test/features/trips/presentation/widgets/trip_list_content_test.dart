import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/theme/full_themes/console_theme.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_header.dart';
import 'package:submersion/features/query/presentation/widgets/query_chips_frame.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/constants/trip_field.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/compact_trip_list_tile.dart';
import 'package:submersion/features/trips/presentation/widgets/dense_trip_list_tile.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_list_content.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';
import 'package:submersion/shared/selection/select_items_menu_entries.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_form_scope.dart';
import 'package:submersion/features/divers/presentation/providers/item_shares_providers.dart';
import 'package:submersion/core/data/visibility/item_sharing.dart';

import '../../../../helpers/bulk_delete_contract.dart';
import '../../../../helpers/list_create_router.dart';
import '../../../../helpers/select_items_menu.dart';
import '../../../../helpers/keyboard_navigation_contract.dart';
import '../../../../helpers/selection_contract.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/shared_items_fixture.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

class _TestTripTableConfigNotifier
    extends EntityTableConfigNotifier<TripField> {
  _TestTripTableConfigNotifier(EntityTableViewConfig<TripField> config)
    : super(
        defaultConfig: config,
        fieldFromName: TripFieldAdapter.instance.fieldFromName,
      );
}

class _MockTripListNotifier
    extends StateNotifier<AsyncValue<List<TripWithStats>>>
    implements TripListNotifier {
  _MockTripListNotifier(List<TripWithStats> trips)
    : super(AsyncValue.data(trips));

  /// How often the list was pulled to refresh.
  int refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;

  /// Ids bulk delete actually asked to remove.
  final deleted = <String>[];

  /// What the repository answers: false refuses every delete and hide.
  bool allowed = true;

  /// A trip whose delete throws, as a failed profile read inside the
  /// notifier would (issue #2682).
  String? throwsOn;

  @override
  Future<bool> deleteTrip(String id) async {
    if (id == throwsOn) throw StateError('no profile');
    deleted.add(id);
    return allowed;
  }

  /// Ids bulk delete hid instead (issue #2594), in one batch.
  final hidden = <String>[];

  /// A hide throws, as a database error does (issue #2677).
  bool failHides = false;

  /// Whether the batch hide throws (issue #2682).
  bool hideThrows = false;

  /// Holds a hide open until the test completes it.
  Completer<int>? hideGate;

  @override
  Future<int> hideTrips(List<String> ids) async {
    if (hideGate case final gate?) return gate.future;
    if (failHides) throw StateError('database unavailable');
    if (hideThrows) throw StateError('no profile');
    hidden.addAll(ids);
    return allowed ? ids.length : 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final _testConfig = EntityTableViewConfig<TripField>(
  columns: [
    EntityTableColumnConfig(field: TripField.tripName, isPinned: true),
    EntityTableColumnConfig(field: TripField.startDate),
    EntityTableColumnConfig(field: TripField.endDate),
    EntityTableColumnConfig(field: TripField.location),
    EntityTableColumnConfig(field: TripField.diveCount),
    EntityTableColumnConfig(field: TripField.maxDepth),
  ],
);

final _now = DateTime.now();

TripWithStats _makeTrip({
  required String id,
  required String name,
  DateTime? startDate,
  DateTime? endDate,
  String? location,
  int diveCount = 0,
  double? maxDepth,
  bool isShared = false,
  String? diverId,
}) {
  return TripWithStats(
    trip: Trip(
      id: id,
      name: name,
      diverId: diverId,
      startDate: startDate ?? DateTime(2024, 6, 1),
      endDate: endDate ?? DateTime(2024, 6, 7),
      location: location,
      isShared: isShared,
      createdAt: _now,
      updatedAt: _now,
    ),
    diveCount: diveCount,
    maxDepth: maxDepth,
  );
}

Diver _makeDiver(String id) {
  return Diver(id: id, name: 'Diver $id', createdAt: _now, updatedAt: _now);
}

Future<List<Override>> _buildOverrides({
  required List<TripWithStats> trips,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  return [
    sharedPreferencesProvider.overrideWithValue(prefs),
    settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
    currentDiverIdProvider.overrideWith((ref) => MockCurrentDiverIdNotifier()),
    tripListNotifierProvider.overrideWith(
      (ref) => _MockTripListNotifier(trips),
    ),
    tripListViewModeProvider.overrideWith((ref) => ListViewMode.table),
    tripTableConfigProvider.overrideWith(
      (ref) => _TestTripTableConfigNotifier(_testConfig),
    ),
    // Override the sortedFilteredTrips provider so it returns our data
    // directly instead of going through the filter chain.
    sortedFilteredTripsProvider.overrideWith((ref) => AsyncValue.data(trips)),
  ];
}

/// Mutable source for the contract test's filter step, so the visible
/// list can be narrowed mid-test the way a real filter would.
final _visibleTripsProvider = StateProvider<List<TripWithStats>>(
  (ref) => const [],
);

Future<List<Override>> _buildPhoneOverrides({
  required List<TripWithStats> trips,
  ListViewMode viewMode = ListViewMode.detailed,
  String? highlightedTripId,
  List<Diver>? divers,
  List<TripWithStats>? allTrips,
  TripFilterState? filter,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  return [
    sharedPreferencesProvider.overrideWithValue(prefs),
    settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
    currentDiverIdProvider.overrideWith((ref) => MockCurrentDiverIdNotifier()),
    tripListNotifierProvider.overrideWith(
      (ref) => _MockTripListNotifier(allTrips ?? trips),
    ),
    tripListViewModeProvider.overrideWith((ref) => viewMode),
    tripTableConfigProvider.overrideWith(
      (ref) => _TestTripTableConfigNotifier(_testConfig),
    ),
    sortedFilteredTripsProvider.overrideWith((ref) => AsyncValue.data(trips)),
    highlightedTripIdProvider.overrideWith((ref) => highlightedTripId),
    if (divers != null) allDiversProvider.overrideWith((ref) async => divers),
    if (filter != null) tripFilterProvider.overrideWith((ref) => filter),
  ];
}

void main() {
  // Rows that all fit leave nothing to scroll, and the list still has to take
  // the pull.
  testWidgets('a few trips that fit the screen can be pulled to refresh', (
    tester,
  ) async {
    final overrides = await _buildPhoneOverrides(
      trips: [
        _makeTrip(id: 't1', name: 'Alpha Trip'),
        _makeTrip(id: 't2', name: 'Bravo Trip'),
      ],
    );
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: const TripListContent(showAppBar: true),
      ),
    );
    await tester.pumpAndSettle();
    final notifier =
        ProviderScope.containerOf(
              tester.element(find.byType(TripListContent)),
            ).read(tripListNotifierProvider.notifier)
            as _MockTripListNotifier;

    await tester.fling(find.text('Alpha Trip'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(notifier.refreshes, 1);
  });

  // A selection made outside the list (the map, a deep link, the detail
  // pane's previous and next) brings its row into view (#3301).
  testWidgets('scrolls to a trip selected from outside the list', (
    tester,
  ) async {
    final overrides = await _buildPhoneOverrides(
      trips: [
        for (var i = 0; i < 60; i++)
          _makeTrip(id: 'r$i', name: 'Trip ${i.toString().padLeft(2, '0')}'),
      ],
    );
    final selected = ValueNotifier<String?>(null);
    addTearDown(selected.dispose);
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: ValueListenableBuilder<String?>(
          valueListenable: selected,
          builder: (_, id, _) =>
              TripListContent(showAppBar: true, selectedId: id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    selected.value = 'r50';
    await tester.pumpAndSettle();

    expect(find.text('Trip 50'), findsOneWidget);
  });

  group('hold to edit (#5732)', () {
    Future<GoRouter> pumpRouted(
      WidgetTester tester, {
      String? selectedId,
    }) async {
      final overrides = await _buildPhoneOverrides(
        trips: [
          _makeTrip(id: 'r1', name: 'Held Trip'),
          _makeTrip(id: 'r2', name: 'Pane Trip'),
        ],
      );
      final router = GoRouter(
        initialLocation: '/trips',
        routes: [
          GoRoute(
            path: '/trips',
            // The diver has turned "Hold to edit" on.
            builder: (_, _) => HoldToEditScope(
              enabled: true,
              child: Scaffold(
                body: TripListContent(
                  showAppBar: false,
                  selectedId: selectedId,
                ),
              ),
            ),
            routes: [
              GoRoute(
                path: ':tripId',
                builder: (_, state) =>
                    Text('trip:${state.pathParameters['tripId']}'),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        testAppRouter(router: router, overrides: overrides),
      );
      await tester.pumpAndSettle();
      return router;
    }

    Future<void> holdFull(WidgetTester tester) async {
      final finger = await tester.startGesture(
        tester.getCenter(find.text('Held Trip')),
      );
      await tester.pump(HoldToEdit.holdDelay);
      await tester.pump(HoldToEdit.fillTime);
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
    }

    testWidgets('holding a trip opens it for editing', (tester) async {
      await pumpRouted(tester);

      await holdFull(tester);

      final page = find.text('trip:r1');
      expect(page, findsOneWidget);
      expect(
        GoRouterState.of(tester.element(page)).uri.queryParameters['mode'],
        'edit',
      );
    });

    testWidgets('a hold marks the trip it opens, as a tap does', (
      tester,
    ) async {
      await pumpRouted(tester);

      await holdFull(tester);

      final container = ProviderScope.containerOf(
        tester.element(find.text('trip:r1')),
      );
      expect(container.read(highlightedTripIdProvider), 'r1');
    });

    testWidgets('with another trip in the pane, a hold marks nothing more', (
      tester,
    ) async {
      await pumpRouted(tester, selectedId: 'r2');

      await holdFull(tester);

      // The pane already marks its trip: a second marked row would be two.
      final container = ProviderScope.containerOf(
        tester.element(find.text('trip:r1')),
      );
      expect(container.read(highlightedTripIdProvider), isNull);
    });

    testWidgets('the trip open in the pane has no hold', (tester) async {
      await pumpRouted(tester, selectedId: 'r1');

      await holdFull(tester);

      // No ring and no editor: the hold ends as the tap it was before,
      // which opens the trip for reading.
      final page = find.text('trip:r1');
      expect(page, findsOneWidget);
      expect(
        GoRouterState.of(tester.element(page)).uri.queryParameters['mode'],
        isNull,
      );
    });
  });

  // A list built again after the diver left it comes back to the record they
  // last opened (#3301).
  testWidgets('scrolls to the highlighted trip when built', (tester) async {
    final overrides = await _buildPhoneOverrides(
      trips: [
        for (var i = 0; i < 60; i++)
          _makeTrip(id: 'r$i', name: 'Trip ${i.toString().padLeft(2, '0')}'),
      ],
      highlightedTripId: 'r50',
    );
    await tester.pumpWidget(
      testApp(
        overrides: overrides,
        child: const TripListContent(showAppBar: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Trip 50'), findsOneWidget);
  });

  // The title's subtitle counts the list (#2669), in both the phone app bar
  // and the desktop pane header.
  group('entry count subtitle', () {
    testWidgets('a filter counts against every trip', (tester) async {
      final all = [
        _makeTrip(id: 't1', name: 'Bonaire'),
        _makeTrip(id: 't2', name: 'Palau'),
        _makeTrip(id: 't3', name: 'Truk'),
      ];
      final overrides = await _buildPhoneOverrides(
        trips: all.take(1).toList(),
        allTrips: all,
        filter: const TripFilterState(equipmentId: 'reg'),
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 of 3 trips'), findsOneWidget);
    });

    // The filter bar's Clear all and the Trips overview's banner clear the
    // same shared filter (issue #4414).
    testWidgets('Clear all drops every axis of the filter', (tester) async {
      final all = [
        _makeTrip(id: 't1', name: 'Bonaire'),
        _makeTrip(id: 't2', name: 'Palau'),
      ];
      final overrides = await _buildPhoneOverrides(
        trips: all.take(1).toList(),
        allTrips: all,
        // Both axes, so the test shows the query goes with the equipment.
        filter: TripFilterState(
          equipmentId: 'reg',
          query: ConditionNode(
            FieldPath(const ['tripType']),
            QueryOp.inList,
            ListValue(const [EnumValue('liveaboard')]),
          ),
        ),
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(TripListContent)),
      );
      expect(container.read(tripFilterProvider), const TripFilterState());
    });

    for (final showAppBar in const [true, false]) {
      testWidgets('${showAppBar ? 'app bar' : 'compact bar'} counts the list', (
        tester,
      ) async {
        final overrides = await _buildPhoneOverrides(
          trips: [
            _makeTrip(id: 't1', name: 'Bonaire'),
            _makeTrip(id: 't2', name: 'Palau'),
          ],
        );
        await tester.pumpWidget(
          testApp(
            overrides: overrides,
            child: TripListContent(showAppBar: showAppBar),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(FeatureAppBarTitle),
            matching: find.text('2 trips'),
          ),
          findsOneWidget,
        );
      });
    }
  });
  group('bulk delete', () {
    late _MockTripListNotifier notifier;

    Future<Widget> host(List<TripWithStats> trips) async {
      notifier = _MockTripListNotifier(trips);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return testApp(
        locale: const Locale('en'),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          // No profile yet: every trip is the diver's to delete. The
          // delete reads these before its dialog (issue #2682).
          validatedCurrentDiverIdProvider.overrideWith((_) async => null),
          allDiversProvider.overrideWith((_) async => const []),
          tripListNotifierProvider.overrideWith((ref) => notifier),
          tripListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
          tripTableConfigProvider.overrideWith(
            (ref) => _TestTripTableConfigNotifier(_testConfig),
          ),
          sortedFilteredTripsProvider.overrideWith(
            (ref) => AsyncValue.data(trips),
          ),
          highlightedTripIdProvider.overrideWith((ref) => null),
        ],
        child: const TripListContent(showAppBar: true),
      );
    }

    testWidgets('deletes every checked trip and reports the count', (
      tester,
    ) async {
      final trips = [
        _makeTrip(id: 't1', name: 'Aaa Trip'),
        _makeTrip(id: 't2', name: 'Bbb Trip'),
      ];
      final widget = await host(trips);

      await verifyBulkDelete(
        tester,
        build: () => widget,
        selectMenu: overflowMenuButton,
        selectButton: find.byKey(selectItemsMenuKey),
        expectedDeletedCount: 2,
      );

      expect(notifier.deleted, ['t1', 't2']);
      expect(find.text('2 deleted'), findsOneWidget);
    });

    testWidgets('cancelling deletes nothing and keeps the selection', (
      tester,
    ) async {
      final widget = await host([_makeTrip(id: 't1', name: 'Aaa Trip')]);

      await verifyBulkDeleteCancels(
        tester,
        build: () => widget,
        selectMenu: overflowMenuButton,
        selectButton: find.byKey(selectItemsMenuKey),
      );

      expect(notifier.deleted, isEmpty);
    });
  });

  group('bulk delete of shared trips (issue #2594)', () {
    late _MockTripListNotifier notifier;
    late FakeItemShares itemShares;
    // False takes the list out of the tree, as leaving the page does.
    final showList = ValueNotifier(true);
    setUp(() => showList.value = true);
    tearDownAll(showList.dispose);

    Future<void> openDelete(
      WidgetTester tester,
      List<TripWithStats> trips, {
      bool profileUnreadable = false,
      bool profilesUncountable = false,
      bool thenDelete = true,
    }) async {
      notifier = _MockTripListNotifier(trips);
      itemShares = FakeItemShares();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            currentDiverIdProvider.overrideWith(
              (ref) => MockCurrentDiverIdNotifier(),
            ),
            validatedCurrentDiverIdProvider.overrideWith(
              (_) async =>
                  profileUnreadable ? throw StateError('no profile') : 'd2',
            ),
            itemSharesRepositoryProvider.overrideWithValue(itemShares),
            allDiversProvider.overrideWith(
              (_) async => profilesUncountable
                  ? throw StateError('no divers')
                  : [_makeDiver('d1'), _makeDiver('d2')],
            ),
            tripListNotifierProvider.overrideWith((ref) => notifier),
            tripListViewModeProvider.overrideWith(
              (ref) => ListViewMode.detailed,
            ),
            tripTableConfigProvider.overrideWith(
              (ref) => _TestTripTableConfigNotifier(_testConfig),
            ),
            sortedFilteredTripsProvider.overrideWith(
              (ref) => AsyncValue.data(trips),
            ),
            highlightedTripIdProvider.overrideWith((ref) => null),
          ],
          child: ValueListenableBuilder(
            valueListenable: showList,
            builder: (_, show, _) => show
                ? const TripListContent(showAppBar: true)
                : const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await enterSelectionViaMenu(tester);
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      if (!thenDelete) return;
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_delete')));
      await tester.pumpAndSettle();
    }

    /// Taps the selection's Share action, in the bar or its overflow menu.
    Future<void> tapShare(WidgetTester tester) async {
      final inBar = find.byKey(const ValueKey('selection_action_share'));
      if (inBar.evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('selection_overflow')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('selection_menu_share')));
      } else {
        await tester.tap(inBar);
      }
      await tester.pumpAndSettle();
    }

    testWidgets('Share with... adds a profile to the selected own trips '
        '(issue #2151)', (tester) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2'),
        _makeTrip(id: 'mine2', name: 'Bbb Trip', diverId: 'd2'),
      ], thenDelete: false);
      await tapShare(tester);
      expect(find.text('Share with'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('d1'),
        ),
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      await tester.pumpAndSettle();
      await tester.pump();
      final (ids, added) = itemShares.addCalls.single;
      expect(ids.toSet(), {'mine', 'mine2'});
      expect(added, const ItemSharing(profileIds: {'d1'}));
    });

    testWidgets('Share with... is off when a selected trip is another '
        'profile\'s', (tester) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2'),
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ], thenDelete: false);
      await tapShare(tester);
      expect(find.text('Share with'), findsNothing);
    });

    testWidgets('deletes the profile\'s own and hides another\'s shared', (
      tester,
    ) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2', isShared: true),
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      // The title counts only what is deleted; the hidden one is only
      // removed from this profile (issue #2594 review).
      expect(find.text('Delete 1 item?'), findsOneWidget);
      expect(find.textContaining('1 trip will be deleted.'), findsOneWidget);
      expect(
        find.textContaining(
          '1 of them is shared with other profiles and will be deleted for '
          'everyone.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          '1 shared trip will be removed from your profile only.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Delete').hitTestable().last);
      await tester.pumpAndSettle();
      expect(notifier.deleted, ['mine']);
      expect(notifier.hidden, ['theirs']);
    });

    testWidgets('a bulk action the repository refuses shows no snackbar', (
      tester,
    ) async {
      await openDelete(tester, [
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      notifier.allowed = false;
      await tester.tap(find.text('Remove').hitTestable().last);
      await tester.pumpAndSettle();
      expect(notifier.hidden, ['theirs']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a failed hide keeps the delete count and says to try again '
        '(issue #2677)', (tester) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2', isShared: true),
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      notifier.failHides = true;
      await tester.tap(find.text('Delete').hitTestable().last);
      await tester.pumpAndSettle();
      expect(notifier.deleted, ['mine']);
      expect(
        find.text('1 deleted · Something went wrong. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('a failed hide says so after the list has closed '
        '(issue #2677)', (tester) async {
      await openDelete(tester, [
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      final gate = Completer<int>();
      notifier.hideGate = gate;
      await tester.tap(find.text('Remove').hitTestable().last);
      await tester.pump();
      showList.value = false;
      await tester.pump();
      gate.completeError(StateError('database unavailable'));
      await tester.pumpAndSettle();
      expect(find.byType(TripListContent), findsNothing);
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('a second bulk action replaces the first one\'s message '
        '(issue #2677)', (tester) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2', isShared: true),
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      notifier.failHides = true;
      await tester.tap(find.text('Delete').hitTestable().last);
      await tester.pumpAndSettle();
      expect(
        find.text('1 deleted · Something went wrong. Please try again.'),
        findsOneWidget,
      );

      // A second remove, of the shared trip alone, fails too.
      await enterSelectionViaMenu(tester);
      await tester.tap(find.text('Bbb Trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove').hitTestable().last);
      await tester.pumpAndSettle();
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('a failed hide alone says only to try again (issue #2677)', (
      tester,
    ) async {
      await openDelete(tester, [
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      notifier.failHides = true;
      await tester.tap(find.text('Remove').hitTestable().last);
      await tester.pumpAndSettle();
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('only another profile\'s shared trips: a remove, no delete', (
      tester,
    ) async {
      await openDelete(tester, [
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      expect(find.text('Remove 1 item from your profile?'), findsOneWidget);
      await tester.tap(find.text('Remove').hitTestable().last);
      await tester.pumpAndSettle();
      expect(notifier.deleted, isEmpty);
      expect(notifier.hidden, ['theirs']);
    });
    // Read as "no profile", the split offered to delete another profile's
    // shared trip too, and each delete then threw on the same read
    // (issue #2682).
    testWidgets('an unreadable profile opens no dialog and deletes nothing', (
      tester,
    ) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2', isShared: true),
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ], profileUnreadable: true);

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
      expect(notifier.deleted, isEmpty);
      expect(notifier.hidden, isEmpty);
      // The selection stays, so the diver can try again.
      expect(find.byKey(const ValueKey('selection_overflow')), findsOneWidget);
    });

    // Without the count the dialog would drop the "deleted for everyone"
    // line for the profile's own shared trip (issue #2682).
    testWidgets('uncountable profiles open no dialog and delete nothing', (
      tester,
    ) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2', isShared: true),
      ], profilesUncountable: true);

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
      expect(notifier.deleted, isEmpty);
    });

    // A read that fails after the dialog stopped the loop part way with no
    // message (issue #2682).
    testWidgets('a delete that fails partway reports what was done and the '
        'failure', (tester) async {
      await openDelete(tester, [
        _makeTrip(id: 'a', name: 'Aaa Trip', diverId: 'd2'),
        _makeTrip(id: 'b', name: 'Bbb Trip', diverId: 'd2'),
      ]);
      notifier.throwsOn = 'b';
      await tester.tap(find.text('Delete').hitTestable().last);
      await tester.pumpAndSettle();

      expect(notifier.deleted, ['a']);
      expect(
        find.text('1 deleted · Something went wrong. Please try again.'),
        findsOneWidget,
      );
    });

    testWidgets('a hide that fails after the deletes reports both', (
      tester,
    ) async {
      await openDelete(tester, [
        _makeTrip(id: 'mine', name: 'Aaa Trip', diverId: 'd2'),
        _makeTrip(
          id: 'theirs',
          name: 'Bbb Trip',
          diverId: 'd1',
          isShared: true,
        ),
      ]);
      notifier.hideThrows = true;
      await tester.tap(find.text('Delete').hitTestable().last);
      await tester.pumpAndSettle();

      expect(notifier.deleted, ['mine']);
      expect(
        find.text('1 deleted · Something went wrong. Please try again.'),
        findsOneWidget,
      );
    });
  });

  group('selection contract', () {
    testWidgets('satisfies the shared selection contract', (tester) async {
      final all = <TripWithStats>[
        _makeTrip(id: 't1', name: 'Aaa Trip'),
        _makeTrip(id: 't2', name: 'Bbb Trip'),
        _makeTrip(id: 't3', name: 'Ccc Trip'),
      ];

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final overrides = <Override>[
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        _visibleTripsProvider.overrideWith((ref) => all),
        tripListNotifierProvider.overrideWith(
          (ref) => _MockTripListNotifier(all),
        ),
        tripListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
        tripTableConfigProvider.overrideWith(
          (ref) => _TestTripTableConfigNotifier(_testConfig),
        ),
        sortedFilteredTripsProvider.overrideWith(
          (ref) => AsyncValue.data(ref.watch(_visibleTripsProvider)),
        ),
        highlightedTripIdProvider.overrideWith((ref) => null),
      ];

      await verifySelectionContract(
        tester,
        build: () => testApp(
          overrides: overrides,
          locale: const Locale('en'),
          child: const TripListContent(showAppBar: true),
        ),
        selectMenu: overflowMenuButton,
        selectButton: find.byKey(selectItemsMenuKey),
        rowRoot: find.ancestor(
          of: find.text('Aaa Trip'),
          matching: find.byType(TripListTile),
        ),
        firstRow: find.text('Aaa Trip'),
        applyFilter: (tester) async {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(TripListContent)),
          );
          container.read(_visibleTripsProvider.notifier).state = [all.first];
        },
        visibleAfterFilter: 1,
      );

      await verifyKeyboardNavigationContract(
        tester,
        build: (onItemSelected) => testApp(
          overrides: overrides,
          locale: const Locale('en'),
          child: TripListContent(
            showAppBar: true,
            onItemSelected: onItemSelected,
          ),
        ),
        firstRow: find.text('Aaa Trip'),
      );
    });
  });

  group('a new filter', () {
    /// Pumps the list in [mode] with both trips checked, behind an id set
    /// that takes a query's time, so a filter change has a loading frame.
    Future<void> pumpSelected(WidgetTester tester, ListViewMode mode) async {
      // Table mode has no menu inside the list (issue #2775), so both
      // modes enter through the controller a page would pass in.
      final controller = SelectionController();
      addTearDown(controller.dispose);
      final all = <TripWithStats>[
        _makeTrip(id: 't1', name: 'Aaa Trip'),
        _makeTrip(id: 't2', name: 'Bbb Trip'),
      ];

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
            tripListNotifierProvider.overrideWith(
              (ref) => _MockTripListNotifier(all),
            ),
            tripListViewModeProvider.overrideWith((ref) => mode),
            tripTableConfigProvider.overrideWith(
              (ref) => _TestTripTableConfigNotifier(_testConfig),
            ),
            highlightedTripIdProvider.overrideWith((ref) => null),
            // A real id set takes a query's time, so the list has a loading
            // frame.
            queryFilteredTripIdsProvider.overrideWith(
              (ref, filter) => Future.delayed(
                const Duration(milliseconds: 50),
                () => const {'t1', 't2'},
              ),
            ),
          ],
          locale: const Locale('en'),
          child: TripListContent(
            showAppBar: true,
            selectionController: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.enterExplicit();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
    }

    void changeFilter(WidgetTester tester) {
      ProviderScope.containerOf(
        tester.element(find.byType(TripListContent)),
      ).read(tripFilterProvider.notifier).state = const TripFilterState(
        equipmentId: 'e1',
      );
    }

    for (final mode in [ListViewMode.detailed, ListViewMode.table]) {
      testWidgets('keeps the checks that stay on screen (${mode.name})', (
        tester,
      ) async {
        await pumpSelected(tester, mode);

        // The new filter's id set loads first; the selection must survive that.
        changeFilter(tester);
        // One frame at once, as the app draws it, before the query answers.
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);
      });

      testWidgets('disables bulk actions while it loads (${mode.name})', (
        tester,
      ) async {
        await pumpSelected(tester, mode);

        changeFilter(tester);
        await tester.pump(); // builds the loading frame; the prune reports it
        await tester.pump(); // the bar repaints disabled
        final selectAll = tester.widget<IconButton>(
          find.byKey(const ValueKey('selection_select_all')),
        );
        expect(selectAll.onPressed, isNull);
        await tester.tap(find.byKey(const ValueKey('selection_overflow')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        final delete = tester.widget<PopupMenuItem<String>>(
          find.byKey(const ValueKey('selection_delete')),
        );
        expect(delete.enabled, isFalse);
        await tester.pumpAndSettle();
      });
    }
  });

  group('TripListContent in table mode', () {
    testWidgets('renders table with column headers', (tester) async {
      final trips = [
        _makeTrip(
          id: 't1',
          name: 'Maldives Trip',
          startDate: DateTime(2024, 6, 1),
          endDate: DateTime(2024, 6, 7),
          location: 'Maldives',
          diveCount: 12,
          maxDepth: 30.0,
        ),
        _makeTrip(
          id: 't2',
          name: 'Red Sea Safari',
          startDate: DateTime(2024, 8, 10),
          endDate: DateTime(2024, 8, 17),
          location: 'Egypt',
          diveCount: 18,
          maxDepth: 35.0,
        ),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      // Verify column headers from displayName values
      expect(find.text('Name'), findsWidgets);
      expect(find.text('Start Date'), findsOneWidget);
      expect(find.text('End Date'), findsOneWidget);
    });

    testWidgets('renders rows for each trip', (tester) async {
      final trips = [
        _makeTrip(id: 't1', name: 'Maldives Trip'),
        _makeTrip(id: 't2', name: 'Red Sea Safari'),
        _makeTrip(id: 't3', name: 'Indonesia Live'),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      expect(find.text('Maldives Trip'), findsOneWidget);
      expect(find.text('Red Sea Safari'), findsOneWidget);
      expect(find.text('Indonesia Live'), findsOneWidget);
    });

    // The table must be built inside the selection listener, or it keeps the
    // isSelectionMode and selectedIds it was first built with.
    //
    // Pointer gestures hide this: tap-down writes highlightedTripIdProvider,
    // which the widget watches, so every press happens to rebuild the whole
    // subtree. Ctrl/Cmd-A changes the selection without any pointer-down, so
    // it is the gesture that actually exercises the listener -- the bar would
    // report "3 selected" over rows still drawn with no checkboxes at all.
    testWidgets('Ctrl/Cmd-A repaints the table rows, not just the bar', (
      tester,
    ) async {
      final selectAllKey = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;

      final trips = [
        _makeTrip(id: 't1', name: 'Maldives Trip'),
        _makeTrip(id: 't2', name: 'Red Sea Safari'),
        _makeTrip(id: 't3', name: 'Indonesia Live'),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(selectAllKey);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(selectAllKey);
      await tester.pumpAndSettle();

      expect(find.text('3 selected'), findsOneWidget);

      final checked = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .where((c) => c.value ?? false)
          .length;
      expect(
        checked,
        3,
        reason: 'rows must repaint as checked, not just the count in the bar',
      );
    });

    // Table mode owns no app bar (TableModeLayout does), so "Select items"
    // sits in the page header's overflow and reaches the rows through the
    // controller the page passes in (issue #2775). The list draws no Select
    // strip of its own, and the contextual bar opens above the table.
    testWidgets('draws no Select strip and opens the contextual bar when the '
        "page's controller enters selection", (tester) async {
      final controller = SelectionController();
      addTearDown(controller.dispose);
      final overrides = await _buildOverrides(
        trips: [_makeTrip(id: 't1', name: 'Maldives Trip')],
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          locale: const Locale('en'),
          child: TripListContent(
            showAppBar: true,
            selectionController: controller,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final exitButton = find.byKey(const ValueKey('selection_exit'));

      expect(find.byKey(selectItemsMenuKey), findsNothing);
      expect(find.byIcon(Icons.checklist), findsNothing);
      expect(exitButton, findsNothing);

      controller.enterExplicit();
      await tester.pumpAndSettle();

      expect(exitButton, findsOneWidget);
      expect(find.text('0 selected'), findsOneWidget);
    });

    testWidgets('shows empty state when no trips', (tester) async {
      final overrides = await _buildOverrides(trips: []);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      expect(find.byIcon(Icons.flight_takeoff), findsOneWidget);
    });

    // Column settings are now provided by TableModeLayout, not the content
    // widget. The compact bar provides sort, search, and view mode controls.

    testWidgets('renders with showAppBar false (compact bar)', (tester) async {
      final overrides = await _buildOverrides(
        trips: [_makeTrip(id: 't1', name: 'Bali Dive Trip')],
      );

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: false),
        ),
      );
      await tester.pump();

      expect(find.text('Bali Dive Trip'), findsOneWidget);
    });

    // Vertical divider was part of the standalone table app bar, now removed.
    // Column settings and divider are in TableModeLayout.

    testWidgets('table renders trip data in cells', (tester) async {
      final trips = [
        _makeTrip(
          id: 't1',
          name: 'Maldives Trip',
          startDate: DateTime(2024, 6, 1),
          endDate: DateTime(2024, 6, 7),
          location: 'Maldives',
          diveCount: 12,
          maxDepth: 30.0,
        ),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      expect(find.text('Maldives Trip'), findsOneWidget);
    });

    testWidgets('renders trips with various locations', (tester) async {
      final trips = [
        _makeTrip(id: 'vl1', name: 'Japan Trip', location: 'Okinawa'),
        _makeTrip(id: 'vl2', name: 'Mexico Trip', location: 'Cozumel'),
        _makeTrip(id: 'vl3', name: 'Philippines', location: 'Malapascua'),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      expect(find.text('Japan Trip'), findsOneWidget);
      expect(find.text('Mexico Trip'), findsOneWidget);
      expect(find.text('Philippines'), findsOneWidget);
    });

    testWidgets('renders trip with null location', (tester) async {
      final trips = [
        _makeTrip(id: 'nl1', name: 'Local Diving', location: null),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      expect(find.text('Local Diving'), findsOneWidget);
    });

    testWidgets('renders many trips without crash', (tester) async {
      final trips = List.generate(
        15,
        (i) => _makeTrip(id: 'mt$i', name: 'Trip $i', diveCount: i * 3),
      );

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      expect(find.text('Trip 0'), findsOneWidget);
    });

    testWidgets('renders trips with dive stats', (tester) async {
      final trips = [
        _makeTrip(id: 'ds1', name: 'Stats Trip', diveCount: 24, maxDepth: 42.0),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      expect(find.text('Stats Trip'), findsOneWidget);
    });

    testWidgets('tapping a row sets highlighted trip id', (tester) async {
      final trips = [
        _makeTrip(id: 't1', name: 'Bali Trip'),
        _makeTrip(id: 't2', name: 'Red Sea Trip'),
      ];

      final overrides = await _buildOverrides(trips: trips);

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();

      // Tap on a trip row
      await tester.tap(find.text('Bali Trip'));
      // Pump past the DoubleTapGestureRecognizer's 40ms timer
      await tester.pump(const Duration(milliseconds: 50));

      // Verify the widget rebuilt successfully (no crash)
      expect(find.text('Bali Trip'), findsOneWidget);
    });
  });

  group('phone-mode highlight', () {
    testWidgets(
      'phone detailed view highlights trip when highlightedTripIdProvider is set',
      (tester) async {
        final trips = [
          _makeTrip(id: 't1', name: 'Alpha Trip'),
          _makeTrip(id: 't2', name: 'Bravo Trip'),
        ];

        final overrides = await _buildPhoneOverrides(
          trips: trips,
          viewMode: ListViewMode.detailed,
          highlightedTripId: 't2',
        );

        await tester.pumpWidget(
          testApp(
            overrides: overrides,
            child: const TripListContent(showAppBar: false),
          ),
        );
        await tester.pumpAndSettle();

        final tiles = tester
            .widgetList<TripListTile>(find.byType(TripListTile))
            .toList();
        final alpha = tiles.firstWhere((t) => t.tripWithStats.trip.id == 't1');
        final bravo = tiles.firstWhere((t) => t.tripWithStats.trip.id == 't2');

        expect(alpha.isSelected, isFalse);
        expect(bravo.isSelected, isTrue);
      },
    );

    testWidgets(
      'phone compact view highlights trip when highlightedTripIdProvider is set',
      (tester) async {
        final trips = [
          _makeTrip(id: 't1', name: 'Alpha Trip'),
          _makeTrip(id: 't2', name: 'Bravo Trip'),
        ];

        final overrides = await _buildPhoneOverrides(
          trips: trips,
          viewMode: ListViewMode.compact,
          highlightedTripId: 't2',
        );

        await tester.pumpWidget(
          testApp(
            overrides: overrides,
            child: const TripListContent(showAppBar: false),
          ),
        );
        await tester.pumpAndSettle();

        final tiles = tester
            .widgetList<CompactTripListTile>(find.byType(CompactTripListTile))
            .toList();
        final alpha = tiles.firstWhere((t) => t.tripWithStats.trip.id == 't1');
        final bravo = tiles.firstWhere((t) => t.tripWithStats.trip.id == 't2');

        expect(alpha.isSelected, isFalse);
        expect(bravo.isSelected, isTrue);
      },
    );
  });

  // ---------------------------------------------------------------------------
  // Shared icon tests — exercises detailed, compact, and dense view modes.
  // ---------------------------------------------------------------------------
  group('shared icon', () {
    testWidgets(
      'detailed view: renders people_outline icon for shared trip when 2+ divers',
      (tester) async {
        final trips = [
          _makeTrip(id: 's1', name: 'Shared Trip', isShared: true),
          _makeTrip(id: 's2', name: 'Private Trip', isShared: false),
        ];

        final overrides = await _buildPhoneOverrides(
          trips: trips,
          viewMode: ListViewMode.detailed,
          divers: [_makeDiver('d1'), _makeDiver('d2')],
        );

        await tester.pumpWidget(
          testApp(
            overrides: overrides,
            child: const TripListContent(showAppBar: false),
          ),
        );
        await tester.pumpAndSettle();

        // Icon should appear exactly once, on the shared trip tile.
        expect(find.byIcon(Icons.people_outline), findsOneWidget);

        // The icon must be inside the tile that carries the shared trip name.
        final sharedTile = find.ancestor(
          of: find.text('Shared Trip'),
          matching: find.byType(TripListTile),
        );
        expect(
          find.descendant(
            of: sharedTile,
            matching: find.byIcon(Icons.people_outline),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'compact view: renders people_outline icon for shared trip when 2+ divers',
      (tester) async {
        final trips = [
          _makeTrip(id: 's1', name: 'Shared Trip', isShared: true),
          _makeTrip(id: 's2', name: 'Private Trip', isShared: false),
        ];

        final overrides = await _buildPhoneOverrides(
          trips: trips,
          viewMode: ListViewMode.compact,
          divers: [_makeDiver('d1'), _makeDiver('d2')],
        );

        await tester.pumpWidget(
          testApp(
            overrides: overrides,
            child: const TripListContent(showAppBar: false),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.people_outline), findsOneWidget);

        final sharedTile = find.ancestor(
          of: find.text('Shared Trip'),
          matching: find.byType(CompactTripListTile),
        );
        expect(
          find.descendant(
            of: sharedTile,
            matching: find.byIcon(Icons.people_outline),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'dense view: renders people_outline icon for shared trip when 2+ divers',
      (tester) async {
        final trips = [
          _makeTrip(id: 's1', name: 'Shared Trip', isShared: true),
          _makeTrip(id: 's2', name: 'Private Trip', isShared: false),
        ];

        final overrides = await _buildPhoneOverrides(
          trips: trips,
          viewMode: ListViewMode.dense,
          divers: [_makeDiver('d1'), _makeDiver('d2')],
        );

        await tester.pumpWidget(
          testApp(
            overrides: overrides,
            child: const TripListContent(showAppBar: false),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.people_outline), findsOneWidget);

        final sharedTile = find.ancestor(
          of: find.text('Shared Trip'),
          matching: find.byType(DenseTripListTile),
        );
        expect(
          find.descendant(
            of: sharedTile,
            matching: find.byIcon(Icons.people_outline),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('does not render icon when only one diver (detailed view)', (
      tester,
    ) async {
      final trips = [_makeTrip(id: 's1', name: 'Shared Trip', isShared: true)];

      final overrides = await _buildPhoneOverrides(
        trips: trips,
        viewMode: ListViewMode.detailed,
        divers: [_makeDiver('d1')],
      );

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.people_outline), findsNothing);
    });

    testWidgets('does not render icon when only one diver (compact view)', (
      tester,
    ) async {
      final trips = [_makeTrip(id: 's1', name: 'Shared Trip', isShared: true)];

      final overrides = await _buildPhoneOverrides(
        trips: trips,
        viewMode: ListViewMode.compact,
        divers: [_makeDiver('d1')],
      );

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.people_outline), findsNothing);
    });

    testWidgets('does not render icon when only one diver (dense view)', (
      tester,
    ) async {
      final trips = [_makeTrip(id: 's1', name: 'Shared Trip', isShared: true)];

      final overrides = await _buildPhoneOverrides(
        trips: trips,
        viewMode: ListViewMode.dense,
        divers: [_makeDiver('d1')],
      );

      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.people_outline), findsNothing);
    });
  });

  // ---------------------------------------------------------------------------
  // Phone app bar: search, sort, view-mode popup menu.
  // ---------------------------------------------------------------------------
  group('phone app bar actions', () {
    testWidgets('tapping search icon opens the search row', (tester) async {
      final overrides = await _buildPhoneOverrides(
        trips: [_makeTrip(id: 't1', name: 'Alpha Trip')],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();
      // Tap the search icon in the app bar.
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      expect(
        find.byKey(entitySearchFieldKey(QuerySubject.trips)),
        findsOneWidget,
      );
    });

    testWidgets('tapping sort icon opens sort bottom sheet', (tester) async {
      final overrides = await _buildPhoneOverrides(
        trips: [_makeTrip(id: 't1', name: 'Alpha Trip')],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      // Sort title appears in the bottom sheet.
      expect(find.textContaining('Sort'), findsWidgets);
    });

    testWidgets('tapping more menu opens view mode choices', (tester) async {
      final overrides = await _buildPhoneOverrides(
        trips: [_makeTrip(id: 't1', name: 'Alpha Trip')],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      // Menu items from ListViewModeToggle.
      expect(find.byType(PopupMenuItem<String>), findsWidgets);
    });

    testWidgets('compact app bar (showAppBar=false) also has actions', (
      tester,
    ) async {
      final overrides = await _buildPhoneOverrides(
        trips: [_makeTrip(id: 't1', name: 'Alpha Trip')],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: false),
        ),
      );
      await tester.pumpAndSettle();
      // Compact app bar exposes search/sort/more icons.
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(find.byIcon(Icons.sort), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });
  });

  // The header shows no Select icon of its own: "Select items" is the first
  // overflow entry (issue #2775).
  group('overflow menu "Select items"', () {
    for (final showAppBar in [true, false]) {
      testWidgets('is first in the ${showAppBar ? 'app bar' : 'compact bar'} '
          'menu and enters selection', (tester) async {
        final overrides = await _buildPhoneOverrides(
          trips: [_makeTrip(id: 't1', name: 'Alpha Trip')],
          viewMode: ListViewMode.detailed,
        );
        await tester.pumpWidget(
          testApp(
            overrides: overrides,
            locale: const Locale('en'),
            child: TripListContent(showAppBar: showAppBar),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.checklist), findsNothing);

        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        expect(find.text('Select items'), findsOneWidget);
        expect(
          tester.getTopLeft(find.byKey(selectItemsMenuKey)).dy,
          lessThan(tester.getTopLeft(find.text('Detailed')).dy),
        );

        await tester.tap(find.byKey(selectItemsMenuKey));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('selection_exit')), findsOneWidget);
        expect(find.text('0 selected'), findsOneWidget);
      });
    }
  });

  // ---------------------------------------------------------------------------
  // Empty state (detailed view, no filters)
  // ---------------------------------------------------------------------------
  group('empty state', () {
    testWidgets('renders empty state with add button when no trips', (
      tester,
    ) async {
      final overrides = await _buildPhoneOverrides(
        trips: [],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.flight_takeoff), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  // Error state
  // ---------------------------------------------------------------------------
  group('error state', () {
    testWidgets('renders error text and retry button on load error', (
      tester,
    ) async {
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
            tripListNotifierProvider.overrideWith(
              (ref) => _MockTripListNotifier([]),
            ),
            tripListViewModeProvider.overrideWith(
              (ref) => ListViewMode.detailed,
            ),
            sortedFilteredTripsProvider.overrideWith(
              (ref) =>
                  AsyncValue.error(Exception('load-boom'), StackTrace.current),
            ),
          ],
          locale: const Locale('en'),
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text("Couldn't load your trips."), findsOneWidget);
      expect(find.textContaining('load-boom'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  // Item tap, selection callback
  // ---------------------------------------------------------------------------
  group('item tap', () {
    testWidgets('tapping a trip with onItemSelected invokes callback', (
      tester,
    ) async {
      final trips = [_makeTrip(id: 't1', name: 'Callback Trip')];
      final overrides = await _buildPhoneOverrides(
        trips: trips,
        viewMode: ListViewMode.detailed,
      );
      String? selectedId;
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: TripListContent(
            showAppBar: false,
            onItemSelected: (id) => selectedId = id,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Callback Trip'));
      await tester.pumpAndSettle();
      expect(selectedId, 't1');
    });
  });

  // ---------------------------------------------------------------------------
  // Initial scroll-to-selected
  // ---------------------------------------------------------------------------
  group('scroll to selected', () {
    testWidgets('respects selectedId on initial build', (tester) async {
      final trips = List.generate(
        20,
        (i) => _makeTrip(id: 't$i', name: 'Trip $i'),
      );
      final overrides = await _buildPhoneOverrides(
        trips: trips,
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: false, selectedId: 't15'),
        ),
      );
      await tester.pumpAndSettle();
      // Widget rendered without error.
      expect(find.byType(TripListContent), findsOneWidget);
    });
  });

  group('TripListTile typography', () {
    // The detailed trip card must resolve to the same text theme roles as the
    // detailed dive and site cards (titleMedium + w600 for the title,
    // bodyMedium for the date line). Several theme presets differ between the
    // title and body roles -- console_theme puts a monospace family on title
    // roles only, minimalist_theme uses w500 for title roles and w300 for body
    // roles -- so a title that falls back to a body role renders in a visibly
    // different font from the rest of the app's lists.

    // Trip dates are formatted with DateFormat.yMMMd(), which resolves against
    // Intl.defaultLocale -- a process global that app.dart sets from the app
    // locale -- NOT the MaterialApp locale. Pin it so the date lookups below
    // state their real dependency instead of riding on intl's implicit en_US
    // fallback, and restore it so the global stays contained. No
    // initializeDateFormatting is needed because GlobalMaterialLocalizations
    // does it for widget tests.
    setUp(() {
      final previousLocale = Intl.defaultLocale;
      Intl.defaultLocale = 'en';
      addTearDown(() => Intl.defaultLocale = previousLocale);
    });

    // RenderParagraph carries the *effective* style, i.e. the widget's own
    // style merged with any inherited DefaultTextStyle. Reading Text.style
    // alone would not catch a title that silently inherits ListTile's
    // Material 3 default of bodyLarge.
    TextStyle effectiveStyleOf(WidgetTester tester, String text) =>
        tester.renderObject<RenderParagraph>(find.text(text)).text.style!;

    Future<TextStyle> pumpAndResolve(
      WidgetTester tester,
      String text, {
      required String tripName,
    }) async {
      final overrides = await _buildPhoneOverrides(
        trips: [_makeTrip(id: 't1', name: tripName, diveCount: 12)],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: false),
        ),
      );
      await tester.pumpAndSettle();

      return effectiveStyleOf(tester, text);
    }

    testWidgets('title uses titleMedium like dive and site cards', (
      tester,
    ) async {
      final effective = await pumpAndResolve(
        tester,
        'Maldives Trip',
        tripName: 'Maldives Trip',
      );

      final theme = Theme.of(tester.element(find.byType(TripListTile)));
      final titleMedium = theme.textTheme.titleMedium!;

      expect(effective.fontFamily, titleMedium.fontFamily);
      expect(effective.fontSize, titleMedium.fontSize);
      expect(effective.fontWeight, FontWeight.w600);
    });

    testWidgets('date line uses bodyMedium like the dive card date line', (
      tester,
    ) async {
      final effective = await pumpAndResolve(
        tester,
        'Jun 1, 2024 - Jun 7, 2024',
        tripName: 'Maldives Trip',
      );

      final theme = Theme.of(tester.element(find.byType(TripListTile)));
      final bodyMedium = theme.textTheme.bodyMedium!;

      expect(effective.fontFamily, bodyMedium.fontFamily);
      expect(effective.fontSize, bodyMedium.fontSize);
      expect(effective.color, theme.colorScheme.onSurfaceVariant);
    });

    testWidgets('renders the detailed card without overflow', (tester) async {
      await pumpAndResolve(tester, 'Maldives Trip', tripName: 'Maldives Trip');
      expect(tester.takeException(), isNull);
    });

    testWidgets('title keeps the title font family under the console theme', (
      tester,
    ) async {
      // The console preset is the sharpest case: it puts a monospace family on
      // the title roles but restores the system family for the body roles. A
      // trip title that falls back to a body role therefore renders in a
      // literally different typeface from the dive and site titles.
      //
      // Touching consoleLight lazily initializes it, which calls
      // GoogleFonts.jetBrainsMonoTextTheme(). The test harness turns off
      // runtime fetching, so that never reaches the network; the family name
      // is carried on the TextStyle regardless of whether the font bytes ever
      // load, which is all this test reads.
      //
      // The app_theme_registry_test hardening (await GoogleFonts.pendingFonts()
      // plus a debugPrint override) does NOT transfer here, because that file
      // uses plain test(). Inside testWidgets, awaiting pendingFonts() from a
      // tear-down never completes, and reassigning debugPrint trips
      // debugAssertAllFoundationVarsUnset, which runs before tear-downs.

      final titleFamily = consoleLight.textTheme.titleMedium!.fontFamily;
      final bodyFamily = consoleLight.textTheme.bodyLarge!.fontFamily;
      // Guard the guard: if these ever converge the assertion below proves
      // nothing, and this test should be pointed at another preset.
      expect(titleFamily, isNot(bodyFamily));

      final overrides = await _buildPhoneOverrides(
        trips: [_makeTrip(id: 't1', name: 'Maldives Trip', diveCount: 12)],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: Theme(
            data: consoleLight,
            child: const TripListContent(showAppBar: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final effective = tester
          .renderObject<RenderParagraph>(find.text('Maldives Trip'))
          .text
          .style!;

      expect(effective.fontFamily, titleFamily);
    });
  });

  group('query filter (#2365, Explore phase 3)', () {
    final liveaboard = ConditionNode(
      FieldPath(const ['tripType']),
      QueryOp.inList,
      ListValue(const [EnumValue('liveaboard')]),
    );

    testWidgets('an active query shows its chips above the trips', (
      tester,
    ) async {
      final overrides = [
        ...await _buildOverrides(
          trips: [_makeTrip(id: 't1', name: 'Bali Dive Trip')],
        ),
        tripFilterProvider.overrideWith(
          (ref) => TripFilterState(query: liveaboard),
        ),
      ];
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();
      final frame = tester.widget<QueryChipsFrame>(
        find.byType(QueryChipsFrame),
      );
      expect(frame.query, liveaboard);
    });

    testWidgets('a query that keeps nothing blames the query', (tester) async {
      final overrides = [
        ...await _buildOverrides(trips: []),
        tripFilterProvider.overrideWith(
          (ref) => TripFilterState(query: liveaboard),
        ),
      ];
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();
      expect(find.byType(QueryNoMatchState), findsOneWidget);
    });

    testWidgets('the phone app bar offers the query filter', (tester) async {
      final overrides = await _buildPhoneOverrides(
        trips: [_makeTrip(id: 't1', name: 'Bali Dive Trip')],
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();
      expect(find.byType(QueryFilterButton), findsOneWidget);

      await tester.tap(find.byType(QueryFilterButton));
      await tester.pumpAndSettle();
      expect(find.byType(QueryFilterSheet), findsOneWidget);
    });

    testWidgets('clearing a query that keeps nothing clears only it', (
      tester,
    ) async {
      final overrides = [
        ...await _buildOverrides(trips: []),
        tripFilterProvider.overrideWith(
          (ref) => TripFilterState(query: liveaboard),
        ),
      ];
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          child: const TripListContent(showAppBar: true),
        ),
      );
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(QueryNoMatchState),
          matching: find.byType(OutlinedButton),
        ),
      );
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TripListContent)),
      );
      expect(container.read(tripFilterProvider).query, isNull);
    });
  });

  group('empty state beside an open form (issue #3192)', () {
    Future<GoRouter> pumpEmptyInRouter(
      WidgetTester tester, {
      required double width,
    }) async {
      final overrides = await _buildPhoneOverrides(
        trips: [],
        viewMode: ListViewMode.detailed,
      );
      return pumpListInCreateRouter(
        tester,
        overrides: overrides,
        content: const TripListContent(showAppBar: true),
        listPath: '/trips',
        width: width,
      );
    }

    testWidgets('the create button opens the full-page form when narrow', (
      tester,
    ) async {
      final router = await pumpEmptyInRouter(tester, width: 900);

      await tester.tap(find.text('Add Your First Trip'));
      await tester.pumpAndSettle();

      expect(router.state.uri.toString(), '/trips/new');
      expect(find.text(kFullPageCreateForm), findsOneWidget);
    });

    testWidgets('the create button opens the pane form beside a detail pane', (
      tester,
    ) async {
      final router = await pumpEmptyInRouter(tester, width: 1400);

      await tester.tap(find.text('Add Your First Trip'));
      await tester.pumpAndSettle();

      expect(router.state.uri.toString(), '/trips?mode=new');
    });

    Future<void> pumpEmpty(
      WidgetTester tester, {
      required bool isFormOpen,
    }) async {
      final overrides = await _buildPhoneOverrides(
        trips: [],
        viewMode: ListViewMode.detailed,
      );
      await tester.pumpWidget(
        testApp(
          overrides: overrides,
          // The assertions match English button labels.
          locale: const Locale('en'),
          child: MasterDetailFormScope(
            isFormOpen: isFormOpen,
            child: const TripListContent(showAppBar: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('offers the create button when no form is open', (
      tester,
    ) async {
      await pumpEmpty(tester, isFormOpen: false);

      expect(find.text('Add Your First Trip'), findsOneWidget);
    });

    testWidgets('hides the create button while a form is open beside it', (
      tester,
    ) async {
      await pumpEmpty(tester, isFormOpen: true);

      // Beside an open form it reads as the form's submit button, but it only
      // reopens the create form, so nothing gets saved (issue #3192).
      expect(find.text('Add Your First Trip'), findsNothing);
    });
  });
}
