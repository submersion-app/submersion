import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/presentation/startup_brightness.dart';
import 'package:submersion/core/presentation/startup_theme.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/insights/domain/observations/observation_rule_id.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';

// ---------------------------------------------------------------------------
// Mock dependencies that avoid touching the real database.
// ---------------------------------------------------------------------------

/// A [DiverSettingsRepository] subclass that stores settings in memory instead
/// of hitting a real SQLite database. This allows testing the real
/// [SettingsNotifier] class (and covering its code) without database access.
class _InMemorySettingsRepository extends DiverSettingsRepository {
  AppSettings? _stored;

  @override
  Future<AppSettings?> getSettingsForDiver(String diverId) async => _stored;

  @override
  Future<AppSettings> createSettingsForDiver(
    String diverId, {
    AppSettings? settings,
  }) async {
    _stored = settings ?? const AppSettings();
    return _stored!;
  }

  @override
  Future<AppSettings> getOrCreateSettingsForDiver(
    String diverId, {
    AppSettings? defaultSettings,
  }) async {
    if (_stored != null) return _stored!;
    _stored = defaultSettings ?? const AppSettings();
    return _stored!;
  }

  @override
  Future<void> updateSettingsForDiver(
    String diverId,
    AppSettings settings, {
    AppSettings? previous,
  }) async {
    _stored = settings;
  }
}

/// A [DiverRepository] subclass that always returns null/empty.
class _EmptyDiverRepository extends DiverRepository {
  @override
  Future<List<Diver>> getAllDivers() async => [];

  @override
  Future<Diver?> getDefaultDiver() async => null;

  @override
  Future<Diver?> getDiverById(String id) async => null;
}

void main() {
  group('Real SettingsNotifier.setShowDetailsPaneForSection', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          diverSettingsRepositoryProvider.overrideWithValue(
            _InMemorySettingsRepository(),
          ),
          diverRepositoryProvider.overrideWithValue(_EmptyDiverRepository()),
          currentDiverIdProvider.overrideWith((ref) => _NullDiverIdNotifier()),
        ],
      );

      // Let the async _initializeAndLoad settle completely. It runs through
      // several awaits: currentDiverIdProvider read, getDiverById (null),
      // getDefaultDiver (null), then _loadSettings (returns defaults).
      // Multiple event-loop ticks are needed for all microtasks to complete.
      await Future.delayed(const Duration(milliseconds: 50));
    });

    tearDown(() {
      container.dispose();
    });

    // Helper to wait for initialization to fully settle. The real
    // SettingsNotifier runs async _initializeAndLoad in the constructor,
    // which goes through several awaits. We must wait for it to complete
    // before calling any setter, otherwise _loadSettings may reset state.
    Future<void> waitForInit() async {
      // Pump multiple event loop ticks to let all microtasks/futures settle
      for (var i = 0; i < 10; i++) {
        await Future.delayed(Duration.zero);
      }
    }

    test('sets showDetailsPaneDives to true', () async {
      // Access the notifier to trigger creation
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).showDetailsPaneDives, isFalse);
      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('dives', true);
      expect(container.read(settingsProvider).showDetailsPaneDives, isTrue);
    });

    test('setFirstDayOfWeek sets the first day (#4232)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(settingsProvider).firstDayOfWeek,
        FirstDayOfWeek.auto,
      );
      await container
          .read(settingsProvider.notifier)
          .setFirstDayOfWeek(FirstDayOfWeek.monday);
      expect(
        container.read(settingsProvider).firstDayOfWeek,
        FirstDayOfWeek.monday,
      );
    });

    test('setChamberHidden toggles hidden chamber ids', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).hiddenChamberIds, isEmpty);
      await container
          .read(settingsProvider.notifier)
          .setChamberHidden('au-townsville', true);
      expect(
        container.read(settingsProvider).hiddenChamberIds,
        contains('au-townsville'),
      );
      await container
          .read(settingsProvider.notifier)
          .setChamberHidden('au-townsville', false);
      expect(container.read(settingsProvider).hiddenChamberIds, isEmpty);
    });

    test('setTankPresetHidden toggles hidden tank presets', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).hiddenTankPresetIds, isEmpty);
      await container
          .read(settingsProvider.notifier)
          .setTankPresetHidden('hp80', true);
      expect(container.read(settingsProvider).hiddenTankPresetIds, {'hp80'});
      await container
          .read(settingsProvider.notifier)
          .setTankPresetHidden('hp80', false);
      expect(container.read(settingsProvider).hiddenTankPresetIds, isEmpty);
    });

    test('setBuiltInHidden toggles one catalog at a time', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);
      await notifier.setBuiltInHidden(BuiltInCatalog.diveRoles, 'solo', true);
      await notifier.setBuiltInHidden(BuiltInCatalog.siteTypes, 'lake', true);
      var settings = container.read(settingsProvider);
      expect(settings.hiddenBuiltIns(BuiltInCatalog.diveRoles), {'solo'});
      expect(settings.hiddenBuiltIns(BuiltInCatalog.siteTypes), {'lake'});

      await notifier.setBuiltInHidden(BuiltInCatalog.diveRoles, 'solo', false);
      settings = container.read(settingsProvider);
      expect(settings.hiddenBuiltIns(BuiltInCatalog.diveRoles), isEmpty);
      expect(settings.hiddenBuiltInIds, {
        'siteTypes': {'lake'},
      });
    });

    test('setTankPresetHidden never hides the default preset', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);
      await notifier.setDefaultTankPreset('steel12');
      await notifier.setTankPresetHidden('steel12', true);
      expect(container.read(settingsProvider).hiddenTankPresetIds, isEmpty);
    });

    test('setDefaultTankPreset shows a hidden preset again', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);
      await notifier.setTankPresetHidden('hp80', true);
      await notifier.setTankPresetHidden('lp85', true);
      await notifier.setDefaultTankPreset('hp80');
      final settings = container.read(settingsProvider);
      expect(settings.defaultTankPreset, 'hp80');
      expect(settings.hiddenTankPresetIds, {'lp85'});

      // Clearing the default leaves the hidden set alone.
      await notifier.setDefaultTankPreset(null);
      expect(container.read(settingsProvider).hiddenTankPresetIds, {'lp85'});
    });

    test('setHomeChipEnabled toggles hidden home chips', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      // All home chips are visible by default.
      expect(container.read(settingsProvider).hiddenHomeChips, isEmpty);

      await container
          .read(settingsProvider.notifier)
          .setHomeChipEnabled('noFly', false);
      expect(
        container.read(settingsProvider).hiddenHomeChips,
        contains('noFly'),
      );

      await container
          .read(settingsProvider.notifier)
          .setHomeChipEnabled('noFly', true);
      expect(container.read(settingsProvider).hiddenHomeChips, isEmpty);
    });

    test('setEmergencyRegion sets and clears the override', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).emergencyRegion, isNull);
      await container.read(settingsProvider.notifier).setEmergencyRegion('US');
      expect(container.read(settingsProvider).emergencyRegion, 'US');
      await container.read(settingsProvider.notifier).setEmergencyRegion(null);
      expect(container.read(settingsProvider).emergencyRegion, isNull);
    });

    test('setAscentRateThresholds stores both rates', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setAscentRateThresholds(warning: 10, critical: 15);
      final settings = container.read(settingsProvider);
      expect(settings.ascentRateWarning, 10);
      expect(settings.ascentRateCritical, 15);
    });

    test('setAscentRateThresholds clamps and keeps critical at or above '
        'warning', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setAscentRateThresholds(warning: 1, critical: 50);
      expect(container.read(settingsProvider).ascentRateWarning, 3);
      expect(container.read(settingsProvider).ascentRateCritical, 20);

      await notifier.setAscentRateThresholds(warning: 15, critical: 8);
      expect(container.read(settingsProvider).ascentRateWarning, 15);
      expect(container.read(settingsProvider).ascentRateCritical, 15);
    });

    test(
      'setDefaultStartPressure keeps a decimal and clamps the range',
      () async {
        container.read(settingsProvider.notifier);
        await waitForInit();
        final notifier = container.read(settingsProvider.notifier);

        await notifier.setDefaultStartPressure(206.8428);
        expect(container.read(settingsProvider).defaultStartPressure, 206.8428);

        await notifier.setDefaultStartPressure(0);
        expect(container.read(settingsProvider).defaultStartPressure, 1);

        await notifier.setDefaultStartPressure(900);
        expect(container.read(settingsProvider).defaultStartPressure, 400);

        await notifier.setDefaultStartPressure(double.nan);
        expect(container.read(settingsProvider).defaultStartPressure, 400);
      },
    );

    test('sets siteMatchSensitivity', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      // Strict for a new diver since issue #5967.
      expect(
        container.read(settingsProvider).siteMatchSensitivity,
        SiteMatchSensitivity.strict,
      );
      await container
          .read(settingsProvider.notifier)
          .setSiteMatchSensitivity(SiteMatchSensitivity.relaxed);
      expect(
        container.read(settingsProvider).siteMatchSensitivity,
        SiteMatchSensitivity.relaxed,
      );
    });

    test('setDefaultCurrency normalises and persists the code', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).defaultCurrency, 'USD');

      // Free-text entry elsewhere means the code can arrive padded or in the
      // wrong case; the setter is the single place that normalises it.
      await container
          .read(settingsProvider.notifier)
          .setDefaultCurrency('  eur ');
      expect(container.read(settingsProvider).defaultCurrency, 'EUR');

      // The derived provider the equipment pages read tracks the change.
      expect(container.read(defaultCurrencyProvider), 'EUR');
    });

    test('setDistanceUnit sets the distance unit (issue #2030)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(settingsProvider).distanceUnit,
        DistanceUnit.kilometers,
      );
      await container
          .read(settingsProvider.notifier)
          .setDistanceUnit(DistanceUnit.miles);
      expect(container.read(settingsProvider).distanceUnit, DistanceUnit.miles);
    });

    test('setImperial and setMetric carry the distance unit', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setImperial();
      expect(container.read(settingsProvider).distanceUnit, DistanceUnit.miles);
      expect(container.read(settingsProvider).unitPreset, UnitPreset.imperial);

      await notifier.setMetric();
      expect(
        container.read(settingsProvider).distanceUnit,
        DistanceUnit.kilometers,
      );
      expect(container.read(settingsProvider).unitPreset, UnitPreset.metric);
    });

    test('setPreferredCurrencyCodes normalises and keeps the order '
        '(issue #4997)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(preferredCurrencyCodesProvider),
        kDefaultPreferredCurrencyCodes,
      );

      await container.read(settingsProvider.notifier).setPreferredCurrencyCodes(
        [' brl', 'EUR', 'brl', 'nope'],
      );
      expect(container.read(settingsProvider).preferredCurrencyCodes, [
        'BRL',
        'EUR',
      ]);
      expect(container.read(preferredCurrencyCodesProvider), ['BRL', 'EUR']);

      // An empty list is a real choice, not a reset to the defaults.
      await container
          .read(settingsProvider.notifier)
          .setPreferredCurrencyCodes(const []);
      expect(container.read(preferredCurrencyCodesProvider), isEmpty);
    });

    test('setDefaultCurrency accepts a code outside the presets', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container.read(settingsProvider.notifier).setDefaultCurrency('isk');
      expect(container.read(settingsProvider).defaultCurrency, 'ISK');
    });

    test('setPpO2DecoBandsConfig stores all six values in a single write '
        '(issue #3580)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setPpO2DecoBandsConfig(
        bandsEnabled: true,
        band1: 1.3,
        band2: 1.4,
        band3: 1.5,
        maxO2DepthEnabled: true,
        maxO2DepthMeters: 7.0,
      );

      final s = container.read(settingsProvider);
      expect(s.ppO2DecoBandsEnabled, isTrue);
      expect(s.ppO2DecoBand1, closeTo(1.3, 1e-9));
      expect(s.ppO2DecoBand2, closeTo(1.4, 1e-9));
      expect(s.ppO2DecoBand3, closeTo(1.5, 1e-9));
      expect(s.maxO2DepthEnabled, isTrue);
      expect(s.maxO2DepthMeters, closeTo(7.0, 1e-9));
    });

    test('the bailout gradient factors are off, and stored as an ordered '
        'pair (#5924)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();
      final notifier = container.read(settingsProvider.notifier);
      var s = container.read(settingsProvider);
      expect(s.plannerBailoutGfEnabled, isFalse);
      expect((s.plannerBailoutGfLow, s.plannerBailoutGfHigh), (100, 100));

      await notifier.setPlannerBailoutGradientFactors(
        enabled: true,
        low: 90,
        high: 80,
      );
      s = container.read(settingsProvider);
      expect(s.plannerBailoutGfEnabled, isTrue);
      expect((s.plannerBailoutGfLow, s.plannerBailoutGfHigh), (90, 90));

      await notifier.setPlannerBailoutGradientFactors(
        enabled: false,
        low: -4,
        high: 140,
      );
      s = container.read(settingsProvider);
      expect(s.plannerBailoutGfEnabled, isFalse);
      expect((s.plannerBailoutGfLow, s.plannerBailoutGfHigh), (1, 100));
      expect(s.plannerBailoutGf, isNull);
    });

    test('a normal GF low raised above the bailout pair takes it along '
        '(issue #5924)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();
      final notifier = container.read(settingsProvider.notifier);
      await notifier.setGradientFactors(40, 80);
      await notifier.setPlannerBailoutGradientFactors(
        enabled: true,
        low: 50,
        high: 60,
      );
      expect(container.read(plannerBailoutGfProvider), (low: 50, high: 60));

      await notifier.setGradientFactors(70, 85);
      expect(container.read(plannerBailoutGfProvider), (low: 70, high: 70));

      // Lowered again, the diver's own pair is back.
      await notifier.setGradientFactors(40, 80);
      expect(container.read(plannerBailoutGfProvider), (low: 50, high: 60));
    });

    test('setPlannerHypercapniaConfig clamps and snaps its inputs '
        '(issue #3743)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();
      final notifier = container.read(settingsProvider.notifier);

      await notifier.setPlannerHypercapniaConfig(
        enabled: true,
        factor: 0.2,
        minutes: -3,
      );
      var s = container.read(settingsProvider);
      expect(s.plannerHypercapniaEnabled, isTrue);
      expect(s.plannerHypercapniaFactor, 1.0);
      expect(s.plannerHypercapniaMinutes, 1);

      await notifier.setPlannerHypercapniaConfig(
        enabled: true,
        factor: 4.3,
        minutes: 99,
      );
      s = container.read(settingsProvider);
      expect(s.plannerHypercapniaFactor, 4.5);
      expect(s.plannerHypercapniaMinutes, 15);
    });

    test(
      'setPpO2DecoBandsConfig snaps off-grid band/depth values (issue #3580)',
      () async {
        container.read(settingsProvider.notifier);
        await waitForInit();
        final notifier = container.read(settingsProvider.notifier);

        await notifier.setPpO2DecoBandsConfig(
          bandsEnabled: false,
          band1: 0.5,
          band2: 2.0,
          band3: 1.37,
          maxO2DepthEnabled: false,
          maxO2DepthMeters: 1.0,
        );

        final s = container.read(settingsProvider);
        // Bands clamp to 1.2-1.6 and snap to the 0.1 bar grid (issue #3580
        // spec: "a slider from 1.2 to 1.6 in 0.1 steps").
        expect(s.ppO2DecoBand1, closeTo(1.2, 1e-9));
        expect(s.ppO2DecoBand2, closeTo(1.6, 1e-9));
        expect(s.ppO2DecoBand3, closeTo(1.4, 1e-9));
        // The explicit depth clamps to 3-9 m and snaps to the 0.5 m grid.
        expect(s.maxO2DepthMeters, closeTo(3.0, 1e-9));

        await notifier.setPpO2DecoBandsConfig(
          bandsEnabled: false,
          band1: 1.2,
          band2: 1.2,
          band3: 1.2,
          maxO2DepthEnabled: false,
          maxO2DepthMeters: 20.0,
        );
        expect(
          container.read(settingsProvider).maxO2DepthMeters,
          closeTo(9.0, 1e-9),
        );
      },
    );

    test('sets showDetailsPaneSites to true', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('sites', true);
      expect(container.read(settingsProvider).showDetailsPaneSites, isTrue);
    });

    test('sets showDetailsPaneBuddies to true', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('buddies', true);
      expect(container.read(settingsProvider).showDetailsPaneBuddies, isTrue);
    });

    test('sets showDetailsPaneTrips to true', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('trips', true);
      expect(container.read(settingsProvider).showDetailsPaneTrips, isTrue);
    });

    test('sets showDetailsPaneEquipment to true', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('equipment', true);
      expect(container.read(settingsProvider).showDetailsPaneEquipment, isTrue);
    });

    test('sets showDetailsPaneDiveCenters to true', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('diveCenters', true);
      expect(
        container.read(settingsProvider).showDetailsPaneDiveCenters,
        isTrue,
      );
    });

    test('sets showDetailsPaneCertifications to true', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('certifications', true);
      expect(
        container.read(settingsProvider).showDetailsPaneCertifications,
        isTrue,
      );
    });

    test('sets showDetailsPaneCourses to true', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('courses', true);
      expect(container.read(settingsProvider).showDetailsPaneCourses, isTrue);
    });

    test('unknown key leaves state unchanged', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final before = container.read(settingsProvider);
      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('nonexistent', true);
      expect(container.read(settingsProvider), before);
    });

    test('can toggle from true back to false', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('dives', true);
      expect(container.read(settingsProvider).showDetailsPaneDives, isTrue);

      await container
          .read(settingsProvider.notifier)
          .setShowDetailsPaneForSection('dives', false);
      expect(container.read(settingsProvider).showDetailsPaneDives, isFalse);
    });
  });

  group('Real SettingsNotifier other setters', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          diverSettingsRepositoryProvider.overrideWithValue(
            _InMemorySettingsRepository(),
          ),
          diverRepositoryProvider.overrideWithValue(_EmptyDiverRepository()),
          currentDiverIdProvider.overrideWith((ref) => _NullDiverIdNotifier()),
        ],
      );

      await Future.delayed(const Duration(milliseconds: 50));
    });

    tearDown(() {
      container.dispose();
    });

    Future<void> waitForInit() async {
      for (var i = 0; i < 10; i++) {
        await Future.delayed(Duration.zero);
      }
    }

    test('switching to psi moves an untouched reserve to 500 psi', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();
      expect(container.read(settingsProvider).plannerReservePressure, 50.0);

      await notifier.setPressureUnit(PressureUnit.psi);
      expect(
        container.read(settingsProvider).plannerReservePressure,
        closeTo(PressureUnit.psi.convert(500, PressureUnit.bar), 1e-9),
      );

      await notifier.setMetric();
      expect(container.read(settingsProvider).plannerReservePressure, 50.0);
    });

    test('a reserve the diver set survives a unit switch', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();
      await notifier.setPlannerReservePressure(40.0);

      await notifier.setImperial();
      expect(container.read(settingsProvider).plannerReservePressure, 40.0);
    });

    test('planner rate defaults clamp to the per-plan rate band', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      await notifier.setPlannerAscentRate(300);
      expect(
        container.read(settingsProvider).plannerAscentRate,
        kPlannerRateMaxMetersPerMinute,
      );
      await notifier.setPlannerFinalAscentRate(0.1);
      expect(
        container.read(settingsProvider).plannerFinalAscentRate,
        kPlannerRateMinMetersPerMinute,
      );
    });

    test('setShowProfilePanelInTableView toggles value', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(settingsProvider).showProfilePanelInTableView,
        isTrue,
      );
      await container
          .read(settingsProvider.notifier)
          .setShowProfilePanelInTableView(false);
      expect(
        container.read(settingsProvider).showProfilePanelInTableView,
        isFalse,
      );
    });

    test('setShowDiveFigure toggles value', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).showDiveFigure, isTrue);
      await container.read(settingsProvider.notifier).setShowDiveFigure(false);
      expect(container.read(settingsProvider).showDiveFigure, isFalse);
    });

    test('setAutoColorCorrection toggles value', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).autoColorCorrection, isFalse);
      await container
          .read(settingsProvider.notifier)
          .setAutoColorCorrection(true);
      expect(container.read(settingsProvider).autoColorCorrection, isTrue);
    });

    test('acceptPlanningDisclaimer persists the confirmation', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(settingsProvider).hasAcceptedPlanningDisclaimer,
        isFalse,
      );
      await container
          .read(settingsProvider.notifier)
          .acceptPlanningDisclaimer();
      expect(
        container.read(settingsProvider).hasAcceptedPlanningDisclaimer,
        isTrue,
      );
    });

    test('setShowDataSourceBadges toggles value', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).showDataSourceBadges, isTrue);
      await container
          .read(settingsProvider.notifier)
          .setShowDataSourceBadges(false);
      expect(container.read(settingsProvider).showDataSourceBadges, isFalse);
    });

    test(
      'setPpO2Limits clamps to the picker grid and holds max >= working',
      () async {
        container.read(settingsProvider.notifier);
        await waitForInit();

        final notifier = container.read(settingsProvider.notifier);

        // Off-grid values (working below 1.2, max below 1.4) are pulled onto
        // the selectable range rather than persisted as-is.
        await notifier.setPpO2Limits(0.9, 1.1);
        expect(container.read(settingsProvider).ppO2MaxWorking, 1.2);
        expect(container.read(settingsProvider).ppO2MaxDeco, 1.4);

        // A max below the working ceiling is raised to it.
        await notifier.setPpO2Limits(1.6, 1.4);
        expect(container.read(settingsProvider).ppO2MaxWorking, 1.6);
        expect(container.read(settingsProvider).ppO2MaxDeco, 1.6);

        // In-range values pass through untouched.
        await notifier.setPpO2Limits(1.3, 1.5);
        expect(container.read(settingsProvider).ppO2MaxWorking, 1.3);
        expect(container.read(settingsProvider).ppO2MaxDeco, 1.5);
      },
    );

    test(
      'setCcrPpO2Limits keeps 0.5-1.6 on a 0.1 grid, high >= low (#2342)',
      () async {
        container.read(settingsProvider.notifier);
        await waitForInit();

        final notifier = container.read(settingsProvider.notifier);
        final initial = container.read(settingsProvider);
        expect(initial.ccrSetpointLow, 0.7);
        expect(initial.ccrSetpointHigh, 1.3);
        expect(initial.ccrDiluentModPpO2, 1.6);

        await notifier.setCcrPpO2Limits(
          setpointLow: 0.1,
          setpointHigh: 1.9,
          diluentModPpO2: 0.05,
        );
        var s = container.read(settingsProvider);
        expect(s.ccrSetpointLow, 0.5);
        expect(s.ccrSetpointHigh, 1.6);
        expect(s.ccrDiluentModPpO2, 0.5);

        // Off-grid values snap to the nearest tenth.
        await notifier.setCcrPpO2Limits(
          setpointLow: 0.74,
          setpointHigh: 1.26,
          diluentModPpO2: 1.55,
        );
        s = container.read(settingsProvider);
        expect(s.ccrSetpointLow, 0.7);
        expect(s.ccrSetpointHigh, 1.3);
        expect(s.ccrDiluentModPpO2, 1.6);

        // A high setpoint below the low one is raised to it.
        await notifier.setCcrPpO2Limits(
          setpointLow: 1.2,
          setpointHigh: 0.9,
          diluentModPpO2: 1.5,
        );
        s = container.read(settingsProvider);
        expect(s.ccrSetpointLow, 1.2);
        expect(s.ccrSetpointHigh, 1.2);
        expect(s.ccrDiluentModPpO2, 1.5);
      },
    );

    test('setCcrPpO2Limits writes the switch depth with the setpoints, '
        'clamped to 0-100 m to the millimeter (#3793)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);
      expect(container.read(settingsProvider).ccrSetpointSwitchDepth, 10.0);

      await notifier.setCcrPpO2Limits(
        setpointLow: 0.7,
        setpointHigh: 1.3,
        diluentModPpO2: 1.6,
        setpointSwitchDepth: 6.0004,
      );
      var s = container.read(settingsProvider);
      expect(s.ccrSetpointSwitchDepth, 6.0);
      expect(s.ccrSetpointHigh, 1.3);

      await notifier.setCcrPpO2Limits(
        setpointLow: 0.7,
        setpointHigh: 1.3,
        diluentModPpO2: 1.6,
        setpointSwitchDepth: 150,
      );
      expect(container.read(settingsProvider).ccrSetpointSwitchDepth, 100.0);

      await notifier.setCcrPpO2Limits(
        setpointLow: 0.7,
        setpointHigh: 1.3,
        diluentModPpO2: 1.6,
        setpointSwitchDepth: -4,
      );
      expect(container.read(settingsProvider).ccrSetpointSwitchDepth, 0.0);

      await notifier.setCcrPpO2Limits(
        setpointLow: 0.7,
        setpointHigh: 1.3,
        diluentModPpO2: 1.6,
        setpointSwitchDepth: 12.2604,
      );
      s = container.read(settingsProvider);
      expect(s.ccrSetpointSwitchDepth, 12.26);
    });

    test('setCcrPpO2Limits without a switch depth keeps the stored one '
        '(#3793)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);
      await notifier.setCcrPpO2Limits(
        setpointLow: 0.7,
        setpointHigh: 1.3,
        diluentModPpO2: 1.6,
        setpointSwitchDepth: 18.0,
      );
      await notifier.setCcrPpO2Limits(
        setpointLow: 0.8,
        setpointHigh: 1.4,
        diluentModPpO2: 1.5,
      );
      final s = container.read(settingsProvider);
      expect(s.ccrSetpointLow, 0.8);
      expect(s.ccrSetpointHigh, 1.4);
      expect(s.ccrSetpointSwitchDepth, 18.0);
      expect(container.read(ccrSetpointSwitchDepthProvider), 18.0);
    });

    test('ascent setpoint stages are stored on the grid (#5923)', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);
      expect(container.read(ccrAscentSetpointStagesProvider), isEmpty);
      await notifier.setCcrAscentSetpointStages(const [
        SetpointStage(depthMeters: 6.0004, setpointBar: 1.54),
        SetpointStage(depthMeters: 21, setpointBar: 1.9),
        SetpointStage(depthMeters: 6, setpointBar: 1.6),
      ]);
      // Deepest first, held to 0.5-1.6 bar on a 0.1 grid, one per depth.
      expect(container.read(ccrAscentSetpointStagesProvider), const [
        SetpointStage(depthMeters: 21, setpointBar: 1.6),
        SetpointStage(depthMeters: 6, setpointBar: 1.6),
      ]);

      await notifier.setCcrAscentSetpointStages(const []);
      expect(container.read(settingsProvider).ccrAscentSetpointStages, isEmpty);
    });

    test('the switch depth ranges and grid helper (#3793)', () {
      expect(SettingsNotifier.ccrSwitchDepthSliderMin, 3.0);
      expect(SettingsNotifier.ccrSwitchDepthSliderMax, 30.0);
      expect(SettingsNotifier.ccrSwitchDepthInputMin, 0.0);
      expect(SettingsNotifier.ccrSwitchDepthInputMax, 100.0);
      expect(SettingsNotifier.ccrSwitchDepthOnGrid(10.0004), 10.0);
      expect(SettingsNotifier.ccrSwitchDepthOnGrid(10.0006), 10.001);
      // A depth typed in feet survives: 30 ft is 9.144 m.
      expect(SettingsNotifier.ccrSwitchDepthOnGrid(9.144), 9.144);
      expect(SettingsNotifier.ccrSwitchDepthOnGrid(-1), 0.0);
      expect(SettingsNotifier.ccrSwitchDepthOnGrid(101), 100.0);
    });

    test('the individual ppO2 setters clamp to the same picker grid', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);

      await notifier.setPpO2MaxWorking(0.8);
      expect(container.read(settingsProvider).ppO2MaxWorking, 1.2);
      await notifier.setPpO2MaxWorking(2.0);
      expect(container.read(settingsProvider).ppO2MaxWorking, 1.6);
      await notifier.setPpO2MaxWorking(1.4);
      expect(container.read(settingsProvider).ppO2MaxWorking, 1.4);

      await notifier.setPpO2MaxDeco(1.0);
      expect(container.read(settingsProvider).ppO2MaxDeco, 1.4);
      await notifier.setPpO2MaxDeco(2.0);
      expect(container.read(settingsProvider).ppO2MaxDeco, 1.6);
      await notifier.setPpO2MaxDeco(1.5);
      expect(container.read(settingsProvider).ppO2MaxDeco, 1.5);
    });

    test('the individual ppO2 setters hold deco >= working', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final notifier = container.read(settingsProvider.notifier);

      // Raising working past deco carries deco up with it.
      await notifier.setPpO2Limits(1.2, 1.4);
      await notifier.setPpO2MaxWorking(1.6);
      expect(container.read(settingsProvider).ppO2MaxWorking, 1.6);
      expect(container.read(settingsProvider).ppO2MaxDeco, 1.6);

      // Lowering deco below working pulls working down with it.
      await notifier.setPpO2Limits(1.5, 1.6);
      await notifier.setPpO2MaxDeco(1.4);
      expect(container.read(settingsProvider).ppO2MaxDeco, 1.4);
      expect(container.read(settingsProvider).ppO2MaxWorking, 1.4);

      // A setter that does not cross the other bound leaves it untouched.
      await notifier.setPpO2Limits(1.3, 1.6);
      await notifier.setPpO2MaxWorking(1.4);
      expect(container.read(settingsProvider).ppO2MaxWorking, 1.4);
      expect(container.read(settingsProvider).ppO2MaxDeco, 1.6);
    });

    test('setDefaultShowAscentRateLine persists the new default', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      // Promoted from session-only to a persisted default in v91; starts off.
      expect(
        container.read(settingsProvider).defaultShowAscentRateLine,
        isFalse,
      );
      await container
          .read(settingsProvider.notifier)
          .setDefaultShowAscentRateLine(true);
      expect(
        container.read(settingsProvider).defaultShowAscentRateLine,
        isTrue,
      );
    });

    test('setDefaultShowPhotoMarkers persists the new default', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      // Added as a persisted default in v96; photo markers start visible.
      expect(container.read(settingsProvider).defaultShowPhotoMarkers, isTrue);
      await container
          .read(settingsProvider.notifier)
          .setDefaultShowPhotoMarkers(false);
      expect(container.read(settingsProvider).defaultShowPhotoMarkers, isFalse);
    });

    test(
      'setShowAscentRateColors toggles the velocity-coloring default',
      () async {
        container.read(settingsProvider.notifier);
        await waitForInit();

        // Coloring now defaults off as of this change.
        expect(container.read(settingsProvider).showAscentRateColors, isFalse);
        await container
            .read(settingsProvider.notifier)
            .setShowAscentRateColors(true);
        expect(container.read(settingsProvider).showAscentRateColors, isTrue);
      },
    );

    test('setCnsCalculationMethod updates state and persists', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(settingsProvider).cnsCalculationMethod,
        CnsCalculationMethod.shearwater,
      );
      await container
          .read(settingsProvider.notifier)
          .setCnsCalculationMethod(CnsCalculationMethod.subsurface);
      expect(
        container.read(settingsProvider).cnsCalculationMethod,
        CnsCalculationMethod.subsurface,
      );
      expect(
        container.read(cnsCalculationMethodProvider),
        CnsCalculationMethod.subsurface,
      );
    });
  });

  group('Real SettingsNotifier safety review settings', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          diverSettingsRepositoryProvider.overrideWithValue(
            _InMemorySettingsRepository(),
          ),
          diverRepositoryProvider.overrideWithValue(_EmptyDiverRepository()),
          currentDiverIdProvider.overrideWith((ref) => _NullDiverIdNotifier()),
        ],
      );
      await Future.delayed(const Duration(milliseconds: 50));
    });

    tearDown(() {
      container.dispose();
    });

    Future<void> waitForInit() async {
      for (var i = 0; i < 10; i++) {
        await Future.delayed(Duration.zero);
      }
    }

    test('setSafetyReviewEnabled persists', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).safetyReviewEnabled, isTrue);
      await notifier.setSafetyReviewEnabled(false);
      expect(container.read(settingsProvider).safetyReviewEnabled, isFalse);
    });

    test('setNoFlyPreset persists', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(settingsProvider).noFlyPreset,
        NoFlyPreset.standard,
      );
      await notifier.setNoFlyPreset(NoFlyPreset.strict);
      expect(container.read(settingsProvider).noFlyPreset, NoFlyPreset.strict);
    });

    test('setSafetyRuleEnabled toggles the disabled-rules set', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      expect(
        container.read(settingsProvider).safetyReviewDisabledRules,
        isEmpty,
      );
      await notifier.setSafetyRuleEnabled(SafetyRuleId.sawtoothProfile, false);
      expect(
        container.read(settingsProvider).safetyReviewDisabledRules,
        contains('sawtoothProfile'),
      );
      await notifier.setSafetyRuleEnabled(SafetyRuleId.sawtoothProfile, true);
      expect(
        container.read(settingsProvider).safetyReviewDisabledRules,
        isEmpty,
      );
    });

    test('the late gas switch overlay default saves and is exposed', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(defaultShowLateGasSwitchesProvider), isTrue);
      await notifier.setDefaultShowLateGasSwitches(false);
      expect(
        container.read(settingsProvider).defaultShowLateGasSwitches,
        isFalse,
      );
      expect(container.read(defaultShowLateGasSwitchesProvider), isFalse);
    });

    test('condition engine toggles persist through the notifier', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).conditionEngineEnabled, isTrue);
      await notifier.setConditionEngineEnabled(false);
      expect(container.read(settingsProvider).conditionEngineEnabled, isFalse);

      expect(container.read(settingsProvider).conditionDisabledRules, isEmpty);
      await notifier.setConditionRuleEnabled(
        ConditionRuleId.cellDivergent,
        false,
      );
      expect(
        container.read(settingsProvider).conditionDisabledRules,
        contains('cellDivergent'),
      );
      await notifier.setConditionRuleEnabled(
        ConditionRuleId.cellDivergent,
        true,
      );
      expect(container.read(settingsProvider).conditionDisabledRules, isEmpty);
    });

    test(
      'setObservationRuleMuted toggles one rule and keeps unknown ids',
      () async {
        final notifier = container.read(settingsProvider.notifier);
        await waitForInit();

        expect(
          container.read(settingsProvider).insightsMutedObservationRules,
          isEmpty,
        );
        await notifier.setObservationRuleMuted(ObservationRuleId.diveGap, true);
        expect(container.read(settingsProvider).insightsMutedObservationRules, {
          'diveGap',
        });
        await notifier.setObservationRuleMuted(
          ObservationRuleId.diveGap,
          false,
        );
        expect(
          container.read(settingsProvider).insightsMutedObservationRules,
          isEmpty,
        );
      },
    );
  });

  group('Real SettingsNotifier perdix overlay settings', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          diverSettingsRepositoryProvider.overrideWithValue(
            _InMemorySettingsRepository(),
          ),
          diverRepositoryProvider.overrideWithValue(_EmptyDiverRepository()),
          currentDiverIdProvider.overrideWith((ref) => _NullDiverIdNotifier()),
        ],
      );

      await Future.delayed(const Duration(milliseconds: 50));
    });

    tearDown(() {
      container.dispose();
    });

    Future<void> waitForInit() async {
      for (var i = 0; i < 10; i++) {
        await Future.delayed(Duration.zero);
      }
    }

    test('defaults: disabled, null position', () async {
      container.read(settingsProvider.notifier);
      await waitForInit();

      final s = container.read(settingsProvider);
      expect(s.perdixOverlayEnabled, isFalse);
      expect(s.perdixOverlayX, isNull);
      expect(s.perdixOverlayY, isNull);
    });

    test('setPerdixOverlayEnabled persists to prefs and state', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      await notifier.setPerdixOverlayEnabled(true);
      expect(container.read(settingsProvider).perdixOverlayEnabled, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('perdix_overlay_enabled'), isTrue);

      await notifier.setPerdixOverlayEnabled(false);
      expect(container.read(settingsProvider).perdixOverlayEnabled, isFalse);
      expect(prefs.getBool('perdix_overlay_enabled'), isFalse);
    });

    test('setPerdixOverlayPosition persists and clamps', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      await notifier.setPerdixOverlayPosition(0.25, 0.75);
      var s = container.read(settingsProvider);
      expect(s.perdixOverlayX, 0.25);
      expect(s.perdixOverlayY, 0.75);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('perdix_overlay_x'), 0.25);
      expect(prefs.getDouble('perdix_overlay_y'), 0.75);

      await notifier.setPerdixOverlayPosition(-2.0, 9.0);
      s = container.read(settingsProvider);
      expect(s.perdixOverlayX, 0.0);
      expect(s.perdixOverlayY, 1.0);
      expect(prefs.getDouble('perdix_overlay_x'), 0.0);
      expect(prefs.getDouble('perdix_overlay_y'), 1.0);
    });

    test(
      'setPerdixOverlayPosition sanitizes non-finite to default corner',
      () async {
        final notifier = container.read(settingsProvider.notifier);
        await waitForInit();

        await notifier.setPerdixOverlayPosition(double.nan, double.infinity);
        final s = container.read(settingsProvider);
        expect(s.perdixOverlayX, 1.0);
        expect(s.perdixOverlayY, 0.0);
      },
    );
  });

  group('Real SettingsNotifier color accent toggles', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          diverSettingsRepositoryProvider.overrideWithValue(
            _InMemorySettingsRepository(),
          ),
          diverRepositoryProvider.overrideWithValue(_EmptyDiverRepository()),
          currentDiverIdProvider.overrideWith((ref) => _NullDiverIdNotifier()),
        ],
      );

      await Future.delayed(const Duration(milliseconds: 50));
    });

    tearDown(() {
      container.dispose();
    });

    Future<void> waitForInit() async {
      for (var i = 0; i < 10; i++) {
        await Future.delayed(Duration.zero);
      }
    }

    test('default to false', () {
      expect(const AppSettings().accentNavIcons, isFalse);
      expect(const AppSettings().accentSectionHeaders, isFalse);
      expect(const AppSettings().accentListIcons, isFalse);
    });

    // Repository persistence is covered by
    // diver_settings_repository_accents_test.dart against a real database:
    // this harness has no current diver, so _saveSettings() early-returns.
    test('setters update state independently of each other', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(settingsProvider).accentNavIcons, isFalse);

      await notifier.setAccentNavIcons(true);
      var s = container.read(settingsProvider);
      expect(s.accentNavIcons, isTrue);
      expect(s.accentSectionHeaders, isFalse);
      expect(s.accentListIcons, isFalse);

      await notifier.setAccentSectionHeaders(true);
      s = container.read(settingsProvider);
      expect(s.accentSectionHeaders, isTrue);
      expect(s.accentNavIcons, isTrue);
      expect(s.accentListIcons, isFalse);

      await notifier.setAccentListIcons(true);
      s = container.read(settingsProvider);
      expect(s.accentListIcons, isTrue);
      expect(s.accentNavIcons, isTrue);
      expect(s.accentSectionHeaders, isTrue);
    });

    test('gate providers reflect the individual toggles', () async {
      final notifier = container.read(settingsProvider.notifier);
      await waitForInit();

      expect(container.read(accentNavIconsProvider), isFalse);
      expect(container.read(accentSectionHeadersProvider), isFalse);
      expect(container.read(accentListIconsProvider), isFalse);

      await notifier.setAccentNavIcons(true);

      expect(container.read(accentNavIconsProvider), isTrue);
      // The other surfaces stay independent.
      expect(container.read(accentSectionHeadersProvider), isFalse);
      expect(container.read(accentListIconsProvider), isFalse);
    });
  });

  group('Real SettingsNotifier cached theme mode', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          diverSettingsRepositoryProvider.overrideWithValue(
            _InMemorySettingsRepository(),
          ),
          diverRepositoryProvider.overrideWithValue(_EmptyDiverRepository()),
          currentDiverIdProvider.overrideWith((ref) => _NullDiverIdNotifier()),
        ],
      );
      // Construct the notifier and let async _initializeAndLoad settle.
      container.read(settingsProvider);
      await Future.delayed(const Duration(milliseconds: 50));
    });

    tearDown(() {
      container.dispose();
    });

    test('hydration writes the default theme mode into prefs', () {
      final prefs = container.read(sharedPreferencesProvider);
      expect(prefs.getString(cachedThemeModeKey), 'system');
    });

    test('setThemeMode mirrors the new value into prefs', () async {
      final notifier = container.read(settingsProvider.notifier);
      final prefs = container.read(sharedPreferencesProvider);

      await notifier.setThemeMode(ThemeMode.dark);
      expect(prefs.getString(cachedThemeModeKey), 'dark');

      await notifier.setThemeMode(ThemeMode.light);
      expect(prefs.getString(cachedThemeModeKey), 'light');

      await notifier.setThemeMode(ThemeMode.system);
      expect(prefs.getString(cachedThemeModeKey), 'system');
    });

    test('hydration writes the default theme preset into prefs', () {
      final prefs = container.read(sharedPreferencesProvider);
      expect(prefs.getString(cachedThemePresetKey), 'submersion');
    });

    test('setThemePresetId mirrors the new preset into prefs', () async {
      // The splash reads this mirror to theme its error screens, so a diver
      // who switched presets must not meet the previous one on next launch.
      final notifier = container.read(settingsProvider.notifier);
      final prefs = container.read(sharedPreferencesProvider);

      await notifier.setThemePresetId('console');
      expect(prefs.getString(cachedThemePresetKey), 'console');

      await notifier.setThemePresetId('deep');
      expect(prefs.getString(cachedThemePresetKey), 'deep');
    });

    test('a preset this build cannot resolve is mirrored unchanged', () async {
      // A database written by a beta build can name a preset the running
      // build does not ship. The mirror keeps the diver's actual choice, so
      // a build that ships it again honours it on its first launch; the
      // splash resolves the fallback at read time instead.
      final notifier = container.read(settingsProvider.notifier);
      final prefs = container.read(sharedPreferencesProvider);

      await notifier.setThemePresetId('kelp');

      expect(prefs.getString(cachedThemePresetKey), 'kelp');
    });
  });
}

/// A [CurrentDiverIdNotifier] mock that always returns null.
class _NullDiverIdNotifier extends StateNotifier<String?>
    implements CurrentDiverIdNotifier {
  _NullDiverIdNotifier() : super(null);

  @override
  Future<void> setCurrentDiver(String id) async => state = id;

  @override
  Future<void> clearCurrentDiver() async => state = null;
}
