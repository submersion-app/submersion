import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_estimate_sheet.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_line_sheet.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_costs_tab.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_app.dart';
import 'trip_cost_sheet_harness.dart';

/// The lines as stored, and what was written.
class _Costs implements TripCostRepository {
  _Costs(this.lines);

  final List<TripCost> lines;
  final updated = <TripCost>[];
  final created = <TripCost>[];
  final deleted = <String>[];

  @override
  Future<List<TripCost>> getForTrip(
    String tripId, {
    required String diverId,
    bool includeSideTrips = true,
  }) async => lines;

  @override
  Future<void> update(TripCost cost, {TripCost? loaded}) async =>
      updated.add(cost);

  @override
  Future<TripCost> create(TripCost cost) async {
    created.add(cost);
    return cost;
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  Stream<void> watchChanges() => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A trip page around the tab: locked until the tab unlocks it.
class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  EditSession<Trip>? session;

  @override
  void dispose() {
    session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TripCardSlotsScope(
      slots: TripCardSlots(
        shown: costTrip,
        layout: costTrip,
        session: session,
        frame: (_, child) => child,
        dayPlanFrame: (_, child) => child,
        showsWhileEmpty: (_) => false,
        openCard: (_) {},
        unlockAt: (_) {
          setState(() => session = EditSession<Trip>(costTrip));
          return session;
        },
        isOpen: (_) => false,
      ),
      child: TripCostsTab(trip: costTrip),
    ),
  );
}

/// What a trip's Costs tab says about the dives its lines cover (issue
/// #5959).
void main() {
  final l = AppLocalizationsEn();
  final five = [for (var i = 1; i <= 5; i++) 'dv$i'];

  Future<_Costs> pump(
    WidgetTester tester,
    List<TripCost> lines, {
    List<TripCostDive> dives = const [],
    List<TripCost> parentLines = const [],
    String? parentTripName = 'Caribbean',
    List<TripCylinderEvent> fills = const [],
    List<DiveCenter> centers = const [],
    Future<TripCostInputs> Function()? readInputs,
  }) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final costs = _Costs(lines);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        router: GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const _Page()),
            GoRoute(
              path: '/dives/:id',
              builder: (_, state) =>
                  Scaffold(body: Text('dive ${state.pathParameters['id']}')),
            ),
          ],
        ),
        overrides: [
          ...overrides,
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          tripCostRepositoryProvider.overrideWithValue(costs),
          tripCostInputsProvider('t1').overrideWith(
            (ref) =>
                readInputs?.call() ??
                Future.value((
                  fills: fills,
                  dives: dives,
                  sideTripNames: const <String, String>{},
                  parentLines: parentLines,
                  parentTripName: parentLines.isEmpty ? null : parentTripName,
                )),
          ),
          allDiveCentersProvider.overrideWith((ref) async => centers),
          diveCenterPricesProvider('c1').overrideWith((ref) async => const []),
          divesForTripProvider('t1').overrideWith((ref) async => <Dive>[]),
          allCoursesProvider.overrideWith((ref) async => const []),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return costs;
  }

  testWidgets('a line says how many dives are used, left and could be added', (
    tester,
  ) async {
    await pump(
      tester,
      [costLine(dives: five)],
      dives: [for (var i = 1; i <= 7; i++) costDive(i)],
    );
    expect(
      find.textContaining(l.trips_costs_divesUsedShort(5, 8, 3)),
      findsOneWidget,
    );
    expect(find.textContaining(l.trips_costs_moreAtCenter(2)), findsOneWidget);
    expect(find.text(l.trips_costs_packageDivesLeft(3)), findsOneWidget);
  });

  testWidgets('a used-up line leaves nothing to add up', (tester) async {
    await pump(
      tester,
      [
        costLine(quantity: 1, dives: ['dv1', 'dv2', 'dv3']),
      ],
      dives: [for (var i = 1; i <= 4; i++) costDive(i)],
    );
    expect(find.textContaining(l.trips_costs_divesOver(3, 2)), findsOneWidget);
    expect(find.textContaining('at this center'), findsNothing);
    expect(find.textContaining('left'), findsNothing);
  });

  testWidgets('a line that covers no dives says nothing of them', (
    tester,
  ) async {
    await pump(
      tester,
      [
        costLine(divesEach: null),
        costLine(id: 'park', kind: PriceKind.parkFee, divesEach: null),
      ],
      dives: [costDive(1)],
    );
    expect(find.textContaining('used'), findsNothing);
    expect(find.textContaining('left'), findsNothing);
  });

  testWidgets('choosing dives unlocks the page and waits for Save', (
    tester,
  ) async {
    final costs = await pump(
      tester,
      [costLine(quantity: 1)],
      dives: [costDive(1), costDive(2)],
    );
    await tester.tap(find.byKey(const Key('trip-cost-boats')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-dives-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-dives-confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-save')));
    await tester.pumpAndSettle();

    final session = tester.state<_PageState>(find.byType(_Page)).session!;
    expect(session.heldChangeCardIds, {'costs'});
    expect(
      find.textContaining(l.trips_costs_divesUsedShort(2, 2, 0)),
      findsOneWidget,
    );
    expect(costs.updated, isEmpty);
    await session.runHeldWrites();
    expect(costs.updated.single.diveIds, ['dv1', 'dv2']);
  });

  testWidgets("a side trip's dive on its larger trip's line links to the "
      'dive', (tester) async {
    await pump(
      tester,
      const [],
      dives: [costDive(1, cost: 45)],
      parentLines: [
        costLine(dives: ['dv1']),
      ],
    );
    expect(
      find.text(
        l.trips_costs_diveOnParentLine('2-Tank Boat Dive', 'Caribbean'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining(r'$'), findsNothing);
    await tester.tap(find.text(l.trips_costs_diveName(1)));
    await tester.pumpAndSettle();
    expect(find.text('dive dv1'), findsOneWidget);
  });

  testWidgets('a line on a larger trip the diver cannot see is named '
      'alone', (tester) async {
    await pump(
      tester,
      const [],
      dives: [costDive(1, cost: 45)],
      parentLines: [
        costLine(dives: ['dv1']),
      ],
      parentTripName: null,
    );
    expect(
      find.text(l.trips_costs_onOtherLine('2-Tank Boat Dive')),
      findsOneWidget,
    );
    expect(find.textContaining(r'$'), findsNothing);
  });

  testWidgets("a dive moved here off the larger trip's line reads as on its "
      'new line', (tester) async {
    await pump(
      tester,
      [
        costLine(id: 'b', description: 'Night boat', dives: ['dv1']),
        costLine(id: 'c', description: 'House reef'),
      ],
      dives: [costDive(1), costDive(2)],
      parentLines: [
        costLine(id: 'p', description: 'Liveaboard', dives: ['dv1']),
      ],
    );
    await tester.tap(find.byKey(const Key('trip-cost-c')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-dives-row')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(l.trips_costs_onOtherLine('Night boat')),
      findsOneWidget,
    );
    expect(
      find.textContaining(l.trips_costs_onOtherLine('Liveaboard')),
      findsNothing,
    );
  });

  EditSession<Trip> sessionOf(WidgetTester tester) =>
      tester.state<_PageState>(find.byType(_Page)).session!;

  // A failed read is tried again for a while, and its future waits for that.
  for (final (how, read) in [
    ('failed', () => Future<TripCostInputs>.error(StateError('unreadable'))),
    ('are being tried again', () => Future<TripCostInputs>.error(Exception())),
    ('never come', () => Completer<TripCostInputs>().future),
  ]) {
    group('while the dives $how', () {
      Future<void> tapAndWait(WidgetTester tester, Key key) async {
        await tester.tap(find.byKey(key));
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      }

      testWidgets('a line still opens, and keeps its dives', (tester) async {
        final costs = await pump(tester, [
          costLine(dives: five),
        ], readInputs: read);
        await tapAndWait(tester, const Key('trip-cost-boats'));
        expect(find.text(l.diveLog_error_loadingDives), findsOneWidget);
        final row = tester.widget<ListTile>(
          find.byKey(const ValueKey('cost-dives-row')),
        );
        expect(row.onTap, isNull);
        await tester.enterText(find.byKey(const ValueKey('cost-amount')), '99');
        await tester.tap(find.byKey(const ValueKey('cost-save')));
        await tester.pumpAndSettle();
        await sessionOf(tester).runHeldWrites();
        final line = costs.updated.single;
        expect((line.unitAmount, line.diveIds), (99.0, five));
      });

      testWidgets('a line can be added and the costs estimated', (
        tester,
      ) async {
        await pump(tester, const [], readInputs: read);
        await tapAndWait(tester, const Key('trip-costs-add'));
        expect(find.byKey(const ValueKey('cost-save')), findsOneWidget);
        Navigator.of(
          tester.element(find.byKey(const ValueKey('cost-save'))),
        ).pop();
        await tester.pumpAndSettle();
        await tapAndWait(tester, const Key('trip-costs-estimate'));
        expect(find.byType(TripCostEstimateSheet), findsOneWidget);
      });
    });
  }

  group('while the dives are being read', () {
    const add = Key('trip-costs-add');
    Future<TripCostInputs> unread() => Completer<TripCostInputs>().future;

    for (final (name, button, sheet) in [
      ('line', add, TripCostLineSheet),
      ('estimate', const Key('trip-costs-estimate'), TripCostEstimateSheet),
    ]) {
      testWidgets('two taps open one $name sheet', (tester) async {
        await pump(tester, const [], readInputs: unread);
        await tester.tap(find.byKey(button));
        await tester.pump();
        await tester.tap(find.byKey(button));
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.byType(sheet), findsOneWidget);
      });
    }

    testWidgets('a tap opens nothing over a page opened since', (tester) async {
      await pump(tester, const [], readInputs: unread);
      await tester.tap(find.byKey(add));
      unawaited(
        GoRouter.of(tester.element(find.byType(_Page))).push('/dives/dv1'),
      );
      await tester.pumpAndSettle();
      expect(find.text('dive dv1'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(TripCostLineSheet), findsNothing);
    });

    testWidgets('leaving the trip ends the wait quietly', (tester) async {
      await pump(tester, const [], readInputs: unread);
      await tester.tap(find.byKey(add));
      GoRouter.of(tester.element(find.byType(_Page))).go('/dives/dv1');
      await tester.pumpAndSettle();
      expect(find.byType(_Page), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(TripCostLineSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('again, a line opens with those read before', (tester) async {
      var reads = 0;
      await pump(
        tester,
        [costLine(dives: five)],
        readInputs: () => ++reads == 1
            ? Future.value((
                fills: const <TripCylinderEvent>[],
                dives: [for (var i = 1; i <= 7; i++) costDive(i)],
                sideTripNames: const <String, String>{},
                parentLines: const <TripCost>[],
                parentTripName: null,
              ))
            : unread(),
      );
      ProviderScope.containerOf(
        tester.element(find.byType(_Page)),
      ).invalidate(tripCostInputsProvider('t1'));
      await tester.pump();
      expect(reads, 2);
      await tester.tap(find.byKey(const Key('trip-cost-boats')));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text(l.diveLog_error_loadingDives), findsNothing);
      await tester.tap(find.byKey(const ValueKey('cost-dives-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cost-dive-dv7')), findsOneWidget);
    });
  });

  testWidgets('a line added to an empty tab is written at Save', (
    tester,
  ) async {
    final costs = await pump(tester, const []);
    expect(find.text(l.trips_costs_empty), findsOneWidget);
    await tester.tap(find.byKey(const Key('trip-costs-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('cost-description')),
      'Park fee',
    );
    await tester.enterText(find.byKey(const ValueKey('cost-amount')), '25');
    await tester.tap(find.byKey(const ValueKey('cost-save')));
    await tester.pumpAndSettle();

    expect(find.text('Park fee'), findsOneWidget);
    expect(find.text(l.trips_costs_empty), findsNothing);
    expect(costs.created, isEmpty);
    await sessionOf(tester).runHeldWrites();
    final line = costs.created.single;
    expect((line.tripId, line.diverId), ('t1', 'd1'));
    expect((line.description, line.total), ('Park fee', 25.0));
    expect(costs.updated, isEmpty);
  });

  testWidgets('marking one line paid today leaves the others as they are', (
    tester,
  ) async {
    final costs = await pump(tester, [
      costLine(status: TripCostStatus.planned),
      costLine(
        id: 'reef',
        status: TripCostStatus.planned,
      ).copyWith(sortOrder: 1),
    ]);
    await withClock(Clock.fixed(DateTime(2026, 11, 4, 23, 30)), () async {
      await tester.tap(find.byKey(const Key('trip-cost-mark-paid-boats')));
      await tester.pumpAndSettle();
    });
    expect(find.byKey(const Key('trip-cost-mark-paid-boats')), findsNothing);
    expect(find.byKey(const Key('trip-cost-mark-paid-reef')), findsOneWidget);
    await sessionOf(tester).runHeldWrites();
    final line = costs.updated.single;
    expect((line.id, line.status), ('boats', TripCostStatus.paid));
    expect(line.paidOn, DateTime.utc(2026, 11, 4));
  });

  testWidgets('a line deleted in the sheet goes at Save', (tester) async {
    final costs = await pump(tester, [costLine(), costLine(id: 'reef')]);
    await tester.tap(find.byKey(const Key('trip-cost-boats')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-delete')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trip-cost-boats')), findsNothing);
    expect(find.byKey(const Key('trip-cost-reef')), findsOneWidget);
    await sessionOf(tester).runHeldWrites();
    expect(costs.deleted, ['boats']);
    expect(costs.updated, isEmpty);
  });

  testWidgets('the estimate opens at the dives logged on the trip', (
    tester,
  ) async {
    await pump(
      tester,
      const [],
      dives: [for (var i = 1; i <= 3; i++) costDive(i)],
      centers: [
        DiveCenter(
          id: 'c1',
          name: 'Blue Ocean',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ],
    );
    await tester.tap(find.byKey(const Key('trip-costs-estimate')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('estimate-dives')),
    );
    expect(field.controller!.text, '3');
  });

  testWidgets('fills add up on one row, apart from the lines', (tester) async {
    TripCylinderEvent fill(String id, double cost) => TripCylinderEvent(
      id: id,
      tripCylinderId: 'tank',
      kind: TripCylinderEventKind.fill,
      occurredAt: DateTime.utc(2026, 11, 3),
      cost: cost,
      currency: 'USD',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    await pump(tester, const [], fills: [fill('f1', 8), fill('f2', 12.5)]);
    expect(find.text(l.trips_costs_fillsRow(2)), findsOneWidget);
    expect(find.text(r'$20.50'), findsOneWidget);
  });

  testWidgets('a dive with a cost of its own opens the dive', (tester) async {
    await pump(tester, const [], dives: [costDive(4, cost: 45)]);
    await tester.tap(find.text(l.trips_costs_diveRow(4)));
    await tester.pumpAndSettle();
    expect(find.text('dive dv4'), findsOneWidget);
  });

  testWidgets("an unnumbered dive on the larger trip's line still shows", (
    tester,
  ) async {
    await pump(
      tester,
      const [],
      dives: [
        TripCostDive(
          id: 'old',
          number: null,
          dateTime: DateTime.utc(2026, 11, 3),
          tripId: 't1',
        ),
      ],
      parentLines: [
        costLine(dives: ['old']),
      ],
    );
    expect(find.text(l.trips_costs_diveUnnumbered), findsOneWidget);
    expect(
      find.text(
        l.trips_costs_diveOnParentLine('2-Tank Boat Dive', 'Caribbean'),
      ),
      findsOneWidget,
    );
  });
}
