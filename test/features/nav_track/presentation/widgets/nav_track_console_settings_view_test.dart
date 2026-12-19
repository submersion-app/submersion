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
    SeacraftEncWaypoint(north: 30, east: 40, name: 'Buoy'),
    SeacraftEncWaypoint(north: -10, east: 0),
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

    testWidgets('says when a plan has no start point', (tester) async {
      await _pump(
        tester,
        _settings(
          plan: const SeacraftEncPlan(
            waypoints: [SeacraftEncWaypoint(north: 1, east: 1)],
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

    test('places nothing without a start point', () {
      expect(
        navTrackPlanPlacements(
          const SeacraftEncPlan(
            waypoints: [SeacraftEncWaypoint(north: 1, east: 1)],
          ),
        ),
        isEmpty,
      );
    });
  });
}
