import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_dives_list.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../dive_day_test_support.dart';

Future<({List<String> debriefs, List<String> opened})> _pump(
  WidgetTester tester,
  List<Dive> dives, {
  Size size = const Size(390, 844),
  double height = 500,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final debriefs = <String>[];
  final opened = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: (await getBaseOverrides()).cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            height: height,
            child: DiveDayDivesList(
              dives: dives,
              onDebrief: (dive) => debriefs.add(dive.id),
              onOpenDive: (dive) => opened.add(dive.id),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (debriefs: debriefs, opened: opened);
}

/// The day's dives on the Dive day page (#6052).
void main() {
  testWidgets('one dive: its number, entry time, duration and what it has', (
    tester,
  ) async {
    await _pump(tester, [
      dayDive(
        'a',
        entry: wall(9, 5),
        exit: wall(9, 52),
        entryLocation: const GeoPoint(24.95, -80.45),
        rating: 4,
        notes: 'Turtle',
      ),
    ]);

    expect(find.text('Dive 1'), findsOneWidget);
    expect(find.textContaining('9:05'), findsOneWidget);
    expect(find.textContaining('47 min'), findsOneWidget);
    expect(find.text('Position saved'), findsOneWidget);
    expect(find.byIcon(Icons.location_on), findsOneWidget);
    expect(find.text('Debrief 2 of 5'), findsOneWidget);
  });

  testWidgets('a dive with no position says so, with its own icon', (
    tester,
  ) async {
    await _pump(tester, [dayDive('a', entry: wall(9), exit: wall(10))]);

    expect(find.text('No position'), findsOneWidget);
    expect(find.byIcon(Icons.location_off), findsOneWidget);
    expect(find.text('Debrief 0 of 5'), findsOneWidget);
  });

  testWidgets('a tap on a surfaced dive asks for its debrief, and the '
      'trailing button opens the dive', (tester) async {
    final log = await _pump(tester, [
      dayDive('a', entry: wall(9), exit: wall(10)),
    ]);

    await tester.tap(find.text('Dive 1'));
    expect(log.debriefs, ['a']);
    expect(log.opened, isEmpty);

    await tester.tap(find.byTooltip('Open dive'));
    expect(log.opened, ['a']);
    expect(log.debriefs, ['a']);
  });

  testWidgets('a dive still in the water says so and has no debrief yet', (
    tester,
  ) async {
    final log = await _pump(tester, [dayDive('a', entry: wall(9))]);

    expect(find.text('In the water'), findsOneWidget);
    expect(find.textContaining('Debrief'), findsNothing);
    await tester.tap(find.text('Dive 1'));
    expect(log.debriefs, isEmpty);
    await tester.tap(find.byTooltip('Open dive'));
    expect(log.opened, ['a']);
  });

  testWidgets('a logged dive with no exit time is out of the water, and a '
      'tap asks for its debrief', (tester) async {
    final log = await _pump(tester, [
      dayDive(
        'a',
        entry: wall(9),
        isDraft: false,
      ).copyWith(runtime: const Duration(minutes: 47)),
    ]);

    expect(find.text('In the water'), findsNothing);
    expect(find.textContaining('47 min'), findsOneWidget);
    expect(find.text('Debrief 0 of 5'), findsOneWidget);
    await tester.tap(find.text('Dive 1'));
    expect(log.debriefs, ['a']);
  });

  testWidgets('eight dives scroll, in order, without overflow', (tester) async {
    await _pump(tester, [
      for (var i = 0; i < 8; i++)
        dayDive('d$i', entry: wall(6 + i), exit: wall(6 + i, 45)),
    ], height: 300);

    expect(tester.takeException(), isNull);
    expect(find.text('Dive 1'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Dive 8'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Dive 8'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Dive 8')).dy,
      greaterThan(tester.getTopLeft(find.text('Dive 7')).dy),
    );
  });

  testWidgets('fits a narrow phone at a large text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, [
      dayDive(
        'a',
        entry: wall(9, 5),
        exit: wall(12, 52),
        entryLocation: const GeoPoint(24.95, -80.45),
      ),
    ], size: const Size(320, 568));

    expect(tester.takeException(), isNull);
  });
}
