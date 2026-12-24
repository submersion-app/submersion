import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_console_settings_view.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_plan_layer.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _plan = SeacraftEncPlan(
  name: 'Reef_Tour',
  origin: GeoPoint(47, 8),
  waypoints: [
    SeacraftEncWaypoint(number: 1, north: 30, east: 40, name: 'Buoy'),
    SeacraftEncWaypoint(number: 2, north: -10, east: 0),
  ],
);

SeacraftEncSettings _settings({
  SeacraftEncPlan? plan = _plan,
  Map<String, String>? values,
}) => SeacraftEncSettings(
  values:
      values ??
      const {
        'MODE': 'M-P',
        'CALIB': '12d, 95.0%, 48.0uT',
        'DECL': '+2.5',
        'DEV': '+0.0',
        'LOG': 'EXT, 1550 pp100m',
        'INST.ANGLE': '-30.0',
        'SEL': '1',
      },
  plan: plan,
  planLoadedAt: DateTime.utc(2026, 9, 1, 8),
);

Future<void> _pump(
  WidgetTester tester,
  SeacraftEncSettings settings, {
  AppSettings appSettings = const AppSettings(),
}) => tester.pumpWidget(
  MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        child: NavTrackConsoleSettingsView(
          settings: settings,
          units: UnitFormatter(appSettings),
        ),
      ),
    ),
  ),
);

void main() {
  group('NavTrackConsoleSettingsView (#5921)', () {
    testWidgets('lists the settings, formatted where known', (tester) async {
      await _pump(tester, _settings());

      expect(find.text('Console settings'), findsOneWidget);
      expect(find.text('M-P'), findsOneWidget);
      expect(find.text('Age 12d · quality 95.0 % · 48.0 µT'), findsOneWidget);
      expect(find.text('+2.5°'), findsOneWidget);
      expect(find.text('0.0°'), findsOneWidget);
      expect(find.text('-30.0°'), findsOneWidget);
      expect(
        find.text('External sensor, 1550 pulses per 100 m'),
        findsOneWidget,
      );
      expect(find.text('Plan loaded'), findsOneWidget);
    });

    testWidgets('shows a value it does not know as written', (tester) async {
      await _pump(
        tester,
        _settings(values: const {'CALIB': 'unknown', 'LOG': 'GPS, 1 Hz'}),
      );
      expect(find.text('unknown'), findsOneWidget);
      expect(find.text('GPS, 1 Hz'), findsOneWidget);
    });

    testWidgets('converts a constant speed to the diver\'s unit', (
      tester,
    ) async {
      await _pump(
        tester,
        _settings(values: const {'LOG': 'ConstSpeed, 60 mpm'}),
        appSettings: const AppSettings(depthUnit: DepthUnit.feet),
      );
      expect(
        find.textContaining('Constant speed, 196.9 ft/min'),
        findsOneWidget,
      );
    });

    testWidgets('lists the plan with the selected target', (tester) async {
      await _pump(tester, _settings());

      expect(find.text('Reef_Tour'), findsOneWidget);
      expect(find.text('Buoy'), findsOneWidget);
      expect(find.text('Waypoint 2'), findsOneWidget);
      expect(find.text('50m at 53°'), findsOneWidget);
      expect(find.text('10m at 180°'), findsOneWidget);
      expect(find.text('1. Buoy'), findsOneWidget);
    });

    testWidgets('numbers the waypoints as the console does when one was '
        'dropped', (tester) async {
      // The parser dropped waypoint 2 (damaged); SEL 3 still names the third.
      await _pump(
        tester,
        _settings(
          values: const {'SEL': '3'},
          plan: const SeacraftEncPlan(
            origin: GeoPoint(47, 8),
            waypoints: [
              SeacraftEncWaypoint(number: 1, north: 30, east: 40),
              SeacraftEncWaypoint(
                number: 3,
                north: -10,
                east: 0,
                name: 'Old Wreck',
              ),
            ],
          ),
        ),
      );
      expect(find.text('3. Old Wreck'), findsOneWidget);
      expect(find.text('Waypoint 2'), findsNothing);
      final third = find.byKey(const ValueKey('nav-track-console-waypoint-3'));
      expect(
        find.descendant(of: third, matching: find.text('3')),
        findsOneWidget,
      );
      expect(tester.widget<Container>(third).decoration, isNotNull);
      expect(
        tester
            .widget<Container>(
              find.byKey(const ValueKey('nav-track-console-waypoint-1')),
            )
            .decoration,
        isNull,
      );
    });

    testWidgets('says when a plan has no start point', (tester) async {
      await _pump(
        tester,
        _settings(
          plan: const SeacraftEncPlan(
            waypoints: [SeacraftEncWaypoint(number: 1, north: 1, east: 1)],
          ),
        ),
      );
      expect(find.text('Unnamed plan'), findsOneWidget);
      expect(
        find.text(
          'This plan has no start point, so it is not drawn on the map.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows no plan section without a plan', (tester) async {
      await _pump(tester, _settings(plan: null));
      expect(find.text('Plan'), findsNothing);
    });

    testWidgets('lists no plan that holds only its start point', (
      tester,
    ) async {
      // A `$` line with no name and no waypoint: kept for the route's
      // fallback anchor, with nothing to list.
      await _pump(
        tester,
        _settings(plan: const SeacraftEncPlan(origin: GeoPoint(47, 8))),
      );
      expect(find.text('M-P'), findsOneWidget);
      expect(find.text('Plan'), findsNothing);
      expect(find.text('Unnamed plan'), findsNothing);
    });

    testWidgets('scales a long waypoint number down instead of wrapping it', (
      tester,
    ) async {
      await _pump(
        tester,
        _settings(
          plan: SeacraftEncPlan(
            origin: const GeoPoint(47, 8),
            waypoints: [
              for (var i = 0; i < 100; i++)
                SeacraftEncWaypoint(
                  number: i + 1,
                  north: i.toDouble(),
                  east: 0,
                ),
            ],
          ),
        ),
      );
      final list = find.descendant(
        of: find.byKey(const ValueKey('nav-track-console-settings')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(find.text('100'), 300, scrollable: list);
      await tester.pumpAndSettle();

      // One line no wider than the number column (Spacing.s24), where a
      // wrapped number would stand two or three lines tall.
      final number = tester.getRect(find.text('100'));
      final name = tester.getRect(find.text('Waypoint 100'));
      expect(number.width, lessThanOrEqualTo(24.5));
      expect(number.height, lessThanOrEqualTo(name.height + 0.5));
    });

    test('shows something only with a setting row or a plan to list', () {
      bool shows(SeacraftEncSettings settings) =>
          NavTrackConsoleSettingsView.showsAnything(settings);

      expect(shows(const SeacraftEncSettings(values: {})), isFalse);
      // SEL names no waypoint here, so it has no row of its own.
      expect(shows(const SeacraftEncSettings(values: {'SEL': '0'})), isFalse);
      expect(
        shows(
          const SeacraftEncSettings(
            values: {},
            plan: SeacraftEncPlan(origin: GeoPoint(47, 8)),
          ),
        ),
        isFalse,
      );
      expect(shows(const SeacraftEncSettings(values: {'MODE': 'M-P'})), isTrue);
      expect(
        shows(SeacraftEncSettings(values: const {}, planLoadedAt: DateTime(1))),
        isTrue,
      );
      expect(
        shows(
          const SeacraftEncSettings(
            values: {},
            plan: SeacraftEncPlan(name: 'Reef_Tour'),
          ),
        ),
        isTrue,
      );
    });
  });

  group('navTrackPlanPlacements', () {
    test('places the start and the waypoints from the start point', () {
      final placements = navTrackPlanPlacements(_plan);
      expect(placements, hasLength(3));
      expect(placements.first.number, 0);
      expect(placements.first.latLng.latitude, 47);
      // 30 m north of the start lies north of it, 40 m east lies east.
      expect(placements[1].latLng.latitude, greaterThan(47));
      expect(placements[1].latLng.longitude, greaterThan(8));
      expect(placements[2].latLng.latitude, lessThan(47));
      expect(placements[1].name, 'Buoy');
    });

    test('numbers the waypoints as the console does', () {
      final placements = navTrackPlanPlacements(
        const SeacraftEncPlan(
          origin: GeoPoint(47, 8),
          waypoints: [
            SeacraftEncWaypoint(number: 1, north: 1, east: 1),
            SeacraftEncWaypoint(number: 3, north: 2, east: 2),
          ],
        ),
      );
      expect(placements.map((p) => p.number), [0, 1, 3]);
    });

    test('places nothing without a start point', () {
      expect(
        navTrackPlanPlacements(
          const SeacraftEncPlan(
            waypoints: [SeacraftEncWaypoint(number: 1, north: 1, east: 1)],
          ),
        ),
        isEmpty,
      );
    });
  });
}
