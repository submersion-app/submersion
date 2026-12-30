import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/data/services/plan_slate_pdf_service.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_export_files.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

final _en = AppLocalizationsEn();

DivePlan _plan({PlanMode mode = PlanMode.oc}) => DivePlan(
  id: 'plan-1',
  name: 'Settings test',
  mode: mode,
  createdAt: DateTime(2026, 7, 5),
  updatedAt: DateTime(2026, 7, 5),
);

List<PlanSlateSetting> _rows(
  DivePlan plan, {
  PlanEngineConfig config = const PlanEngineConfig(),
  AppSettings settings = const AppSettings(),
  AppLocalizations? l10n,
}) => planSlateSettings(
  plan,
  config.resolvedFor(plan),
  UnitFormatter(settings),
  planSlateLabels(l10n ?? _en),
);

/// The one value printed for [label]; fails when the row is missing or
/// printed twice.
String _value(List<PlanSlateSetting> rows, String label) =>
    rows.singleWhere((row) => row.label == label).value;

void main() {
  group('water', () {
    test('a custom salinity prints alone, with no water type', () {
      final rows = _rows(_plan().copyWith(salinityPpt: 5));

      expect(_value(rows, _en.divePlanner_label_salinity), '5.0 ppt');
      expect(
        rows.map((row) => row.label),
        isNot(contains(_en.settings_units_waterType)),
      );
    });

    test('a water type prints when there is no custom salinity', () {
      final fresh = _rows(_plan().copyWith(waterType: WaterType.fresh));
      expect(
        _value(fresh, _en.settings_units_waterType),
        _en.enum_waterType_fresh,
      );
      // An unset type is computed as salt.
      expect(
        _value(_rows(_plan()), _en.settings_units_waterType),
        _en.enum_waterType_salt,
      );
    });
  });

  test('altitude prints in the altitude unit, not the depth unit', () {
    const settings = AppSettings(
      depthUnit: DepthUnit.feet,
      altitudeUnit: AltitudeUnit.meters,
    );
    final rows = _rows(_plan().copyWith(altitude: 2000), settings: settings);

    expect(
      _value(rows, _en.settings_units_altitude),
      const UnitFormatter(settings).formatAltitude(2000),
    );
  });

  test('no setting label ends in a colon in any language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final mode in PlanMode.values) {
        for (final row in _rows(_plan(mode: mode), l10n: l10n)) {
          expect(
            row.label,
            isNot(matches(RegExp(r'[:：]\s*$'))),
            reason: '$locale',
          );
        }
      }
    }
  });

  group('deco ppO2', () {
    test('the flat limit prints while bands are off', () {
      final rows = _rows(_plan());
      expect(_value(rows, _en.divePlanner_gasOptions_ppO2Deco), '1.60 bar');
      expect(
        rows.map((row) => row.label),
        isNot(contains(_en.divePlanner_gasOptions_ppO2DecoBand1)),
      );
    });

    test('bands replace the flat limit, each named for its mixes', () {
      final rows = _rows(
        _plan(),
        config: const PlanEngineConfig(
          ppO2DecoBandsEnabled: true,
          ppO2DecoBand1: 1.4,
          ppO2DecoBand2: 1.5,
          ppO2DecoBand3: 1.6,
        ),
      );
      expect(
        rows.map((row) => row.label),
        isNot(contains(_en.divePlanner_gasOptions_ppO2Deco)),
      );
      expect(
        _value(rows, _en.divePlanner_gasOptions_ppO2DecoBand1),
        '1.40 bar',
      );
      expect(
        _value(rows, _en.divePlanner_gasOptions_ppO2DecoBand2),
        '1.50 bar',
      );
      expect(
        _value(rows, _en.divePlanner_gasOptions_ppO2DecoBand3),
        '1.60 bar',
      );
    });
  });

  test('air breaks name each unit once in every language', () {
    final plan = _plan().copyWith(
      airBreaks: const AirBreakPolicy(o2Seconds: 600, breakSeconds: 300),
    );
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      final value = _value(
        _rows(plan, l10n: l10n),
        l10n.divePlanner_label_airBreaks,
      );
      // The editor's labels end in the unit, in brackets.
      expect(value, isNot(matches(RegExp('[(（]'))), reason: '$locale');
      expect(value, allOf(contains('10 '), contains('5 ')), reason: '$locale');
    }
  });

  test('setpoints leave the unit to their label', () {
    final rows = _rows(
      _plan(mode: PlanMode.ccr).copyWith(setpointLow: 0.7, setpointHigh: 1.3),
    );
    expect(_value(rows, 'Setpoint low (bar)'), '0.70');
    expect(_value(rows, 'Setpoint high (bar)'), '1.30');
  });

  group('surface interval', () {
    test('a repetitive plan prints the interval it depends on', () {
      final rows = _rows(
        _plan().copyWith(surfaceInterval: const Duration(hours: 3, minutes: 5)),
      );
      expect(_value(rows, _en.plannerSeries_surfaceInterval), '3:05');
    });

    test('a first dive prints none', () {
      expect(
        _rows(_plan()).map((row) => row.label),
        isNot(contains(_en.plannerSeries_surfaceInterval)),
      );
    });
  });
}
