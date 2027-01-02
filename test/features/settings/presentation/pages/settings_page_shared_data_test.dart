import 'dart:io';

import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric_color_overrides.dart';
import 'package:submersion/features/dive_types/domain/favourite_dive_types.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/trend_gap_threshold.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain
    show TurnPressureRule;
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_share_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/insights/domain/observations/observation_rule_id.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart'
    show DeleteDiverResult;
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    as domain;
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/pages/settings_page.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/equipment_type_sections.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_color_schemes.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/features/settings/domain/list_arrangements.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart' as trips;
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/gas_calculators/domain/blending/blender_preferences.dart';
import 'package:submersion/core/constants/o2_cell_unit.dart';
import 'package:submersion/core/data/visibility/item_sharing.dart';
import 'package:submersion/features/divers/presentation/providers/item_shares_providers.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';

import '../../../../helpers/shared_items_fixture.dart';

/// Records a Share all my equipment call (issue #2046).
class _FakeShareRepository extends EquipmentShareRepository {
  ({String ownerId, List<String> diverIds})? call;

  @override
  Future<EquipmentShareResult> shareAllForDiver({
    required String ownerId,
    required List<String> diverIds,
  }) async {
    call = (ownerId: ownerId, diverIds: diverIds);
    return const EquipmentShareResult(added: 2, itemsChanged: 2);
  }
}

/// Minimal fake SiteRepository for bulk-share smoke tests.
class _FakeSiteRepository implements SiteRepository {
  final List<domain.DiveSite> _sites;
  _FakeSiteRepository({required List<domain.DiveSite> sites}) : _sites = sites;

  @override
  Future<List<domain.DiveSite>> getAllSites({
    String? diverId,
    List<String>? ids,
  }) async => _sites;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    '${invocation.memberName} is not implemented in _FakeSiteRepository',
  );
}

/// Minimal fake TripRepository for bulk-share smoke tests.
class _FakeTripRepository implements TripRepository {
  final List<trips.Trip> _trips;
  _FakeTripRepository({required List<trips.Trip> tripList}) : _trips = tripList;

  @override
  Future<List<trips.Trip>> getAllTrips({String? diverId}) async => _trips;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    '${invocation.memberName} is not implemented in _FakeTripRepository',
  );
}

/// Fake AppSettingsRepository that tracks writes without DB access.
class _FakeAppSettingsRepository implements AppSettingsRepository {
  /// The gear arrangement is not exercised by these tests; the notifier falls
  /// back to EquipmentArrangement.defaults when the read returns null.
  @override
  Future<EquipmentArrangement?> getEquipmentArrangement() async => null;

  @override
  Future<void> setEquipmentArrangement(
    EquipmentArrangement arrangement,
  ) async {}

  bool _shareByDefault = false;
  bool setShareByDefaultCalled = false;
  bool? lastSetValue;

  /// No database, so nothing ever ticks.
  @override
  Stream<void> watchSettingsChanges() => const Stream.empty();

  @override
  Future<bool> getShareByDefault() async => _shareByDefault;

  @override
  Future<void> setShareByDefault(bool value) async {
    setShareByDefaultCalled = true;
    lastSetValue = value;
    _shareByDefault = value;
  }

  @override
  Future<List<String>?> getNavPrimaryIdsRaw() async => null;

  @override
  Future<void> setNavPrimaryIds(List<String> ids) async {}

  @override
  Future<List<String>?> getNavRailIdsRaw() async => null;

  @override
  Future<void> setNavRailIds(List<String> ids) async {}

  @override
  Future<String?> getRawSetting(String key) async => null;

  @override
  Future<DateTime?> getSettingChangedAt(String key) async => null;

  @override
  Future<void> setRawSetting(String key, String value) async {}
  @override
  Future<BlenderPreferences?> getBlenderPreferences() async => null;
  @override
  Future<void> setBlenderPreferences(BlenderPreferences prefs) async {}

  @override
  Future<bool> getNavAlwaysHideLabelsPhone() async => false;
  @override
  Future<void> setNavAlwaysHideLabelsPhone(bool value) async {}

  @override
  Future<bool> getNavAlwaysHideLabelsDesktop() async => false;
  @override
  Future<void> setNavAlwaysHideLabelsDesktop(bool value) async {}

  @override
  Future<bool> getEquipmentGroupByLocation() async => false;
  @override
  Future<void> setEquipmentGroupByLocation(bool value) async {}
}

/// Mock SettingsNotifier that doesn't access the database.
class _MockSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _MockSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> reload() async {}

  /// Already "loaded": the mock's state is supplied up front.
  @override
  Future<void> get initialLoad async {}

  @override
  Future<void> get settingsLoaded async {}

  @override
  Future<void> toggleGroupTripsInDiveList() async =>
      state = state.copyWith(groupTripsInDiveList: !state.groupTripsInDiveList);

  @override
  Future<void> updateListArrangements(
    ListArrangements Function(ListArrangements current) change,
  ) async =>
      state = state.copyWith(listArrangements: change(state.listArrangements));

  @override
  Future<void> setAccentNavIcons(bool value) async =>
      state = state.copyWith(accentNavIcons: value);

  @override
  Future<void> setAccentSectionHeaders(bool value) async =>
      state = state.copyWith(accentSectionHeaders: value);

  @override
  Future<void> setAccentListIcons(bool value) async =>
      state = state.copyWith(accentListIcons: value);

  @override
  Future<void> setSeascapeAppearance(SeascapeAppearance appearance) async =>
      state = state.copyWith(seascapeAppearance: appearance);

  @override
  Future<void> updateSeascapeAppearance(
    SeascapeAppearance Function(SeascapeAppearance current) change,
  ) async => state = state.copyWith(
    seascapeAppearance: change(state.seascapeAppearance),
  );

  @override
  Future<void> setSeascapeVerticalExaggerationOverride(
    String siteId,
    double? factor,
  ) async {
    final overrides = {...state.seascapeVerticalExaggerationOverrides};
    if (factor == null) {
      overrides.remove(siteId);
    } else {
      overrides[siteId] = factor;
    }
    state = state.copyWith(seascapeVerticalExaggerationOverrides: overrides);
  }

  @override
  Future<void> setChamberHidden(String chamberId, bool hidden) async {
    final ids = {...state.hiddenChamberIds};
    if (hidden) {
      ids.add(chamberId);
    } else {
      ids.remove(chamberId);
    }
    state = state.copyWith(hiddenChamberIds: ids);
  }

  @override
  Future<void> setTankPresetHidden(String presetName, bool hidden) async {
    if (hidden && presetName == state.defaultTankPreset) return;
    final ids = {...state.hiddenTankPresetIds};
    if (hidden) {
      ids.add(presetName);
    } else {
      ids.remove(presetName);
    }
    state = state.copyWith(hiddenTankPresetIds: ids);
  }

  @override
  Future<void> setBuiltInHidden(
    BuiltInCatalog catalog,
    String id,
    bool hidden,
  ) async {
    state = state.copyWith(
      hiddenBuiltInIds: withBuiltInHidden(
        state.hiddenBuiltInIds,
        catalog,
        id,
        hidden,
      ),
    );
  }

  @override
  Future<void> setDiveTypeFavourite(String id, bool favourite) async {
    state = state.copyWith(
      favouriteDiveTypeIds: withDiveTypeFavourite(
        state.favouriteDiveTypeIds,
        id,
        favourite,
      ),
    );
  }

  @override
  Future<void> setEmergencyRegion(String? countryCode) async =>
      state = countryCode == null
      ? state.copyWith(clearEmergencyRegion: true)
      : state.copyWith(emergencyRegion: countryCode);

  @override
  Future<void> setSafetyReviewEnabled(bool value) async =>
      state = state.copyWith(safetyReviewEnabled: value);
  @override
  Future<void> setColdWaterThresholdC(double value) async =>
      state = state.copyWith(coldWaterThresholdC: value);
  @override
  Future<void> setDeepDiveThresholdM(double value) async =>
      state = state.copyWith(deepDiveThresholdM: value);
  @override
  Future<void> setHighO2ThresholdPercent(double value) async =>
      state = state.copyWith(highO2ThresholdPercent: value);
  @override
  Future<void> setNoFlyPreset(NoFlyPreset preset) async =>
      state = state.copyWith(noFlyPreset: preset);
  @override
  Future<void> setHomeChipEnabled(String chipId, bool enabled) async {
    final hidden = {...state.hiddenHomeChips};
    if (enabled) {
      hidden.remove(chipId);
    } else {
      hidden.add(chipId);
    }
    state = state.copyWith(hiddenHomeChips: hidden);
  }

  @override
  Future<void> setHomePanelLayout({
    required List<String> order,
    required Set<String> hidden,
  }) async => state = state.copyWith(
    homePanelOrder: order,
    hiddenHomePanels: hidden,
    homeQuickActionsPlaced: true,
  );

  @override
  Future<void> setHiddenHomeKeyNumbers(Set<String> hidden) async =>
      state = state.copyWith(hiddenHomeKeyNumbers: hidden);

  @override
  Future<void> setSafetyRuleEnabled(SafetyRuleId rule, bool enabled) async {
    final rules = {...state.safetyReviewDisabledRules};
    if (enabled) {
      rules.remove(rule.dbValue);
    } else {
      rules.add(rule.dbValue);
    }
    state = state.copyWith(safetyReviewDisabledRules: rules);
  }

  @override
  Future<void> setConditionEngineEnabled(bool value) async =>
      state = state.copyWith(conditionEngineEnabled: value);

  @override
  Future<void> setConditionRuleEnabled(
    ConditionRuleId rule,
    bool enabled,
  ) async {
    final rules = {...state.conditionDisabledRules};
    if (enabled) {
      rules.remove(rule.dbValue);
    } else {
      rules.add(rule.dbValue);
    }
    state = state.copyWith(conditionDisabledRules: rules);
  }

  @override
  Future<void> setObservationRuleMuted(
    ObservationRuleId rule,
    bool muted,
  ) async {
    final rules = {...state.insightsMutedObservationRules};
    if (muted) {
      rules.add(rule.dbValue);
    } else {
      rules.remove(rule.dbValue);
    }
    state = state.copyWith(insightsMutedObservationRules: rules);
  }

  @override
  Future<void> setDefaultShowGasTimeline(bool value) async =>
      state = state.copyWith(defaultShowGasTimeline: value);
  @override
  Future<void> setDefaultShowAscentRateLine(bool value) async =>
      state = state.copyWith(defaultShowAscentRateLine: value);
  @override
  Future<void> updateChartDefaults(
    AppSettings Function(AppSettings current) change,
  ) async => state = change(state);
  @override
  Future<void> setDefaultShowPhotoMarkers(bool value) async =>
      state = state.copyWith(defaultShowPhotoMarkers: value);
  @override
  Future<void> setDepthUnit(DepthUnit unit) async =>
      state = state.copyWith(depthUnit: unit);
  @override
  Future<void> setTemperatureUnit(TemperatureUnit unit) async =>
      state = state.copyWith(temperatureUnit: unit);
  @override
  Future<void> setPressureUnit(PressureUnit unit) async =>
      state = state.copyWith(pressureUnit: unit);
  @override
  Future<void> setVolumeUnit(VolumeUnit unit) async =>
      state = state.copyWith(volumeUnit: unit);
  @override
  Future<void> setWeightUnit(WeightUnit unit) async =>
      state = state.copyWith(weightUnit: unit);
  @override
  Future<void> setGasConsumptionDisplay(GasConsumptionDisplay display) async =>
      state = state.copyWith(gasConsumptionDisplay: display);

  @override
  Future<void> setGasModel(GasModel model) async =>
      state = state.copyWith(gasModel: model);

  @override
  Future<void> setDefaultPlannerWaterType(PlannerWaterType type) async =>
      state = state.copyWith(defaultPlannerWaterType: type);

  @override
  Future<void> setDefaultCurrency(String currencyCode) async =>
      state = state.copyWith(defaultCurrency: currencyCode);

  @override
  Future<void> setPreferredCurrencyCodes(List<String> codes) async =>
      state = state.copyWith(
        preferredCurrencyCodes: normalizePreferredCurrencyCodes(codes),
      );

  @override
  Future<void> setVisibilityScale({
    WaterType waterType = WaterType.salt,
    required VisibilityScalePreset? preset,
    double? excellentM,
    double? goodM,
    double? moderateM,
  }) async {
    state = state.withVisibilityScale(
      waterType: waterType,
      preset: preset,
      excellentM: excellentM,
      goodM: goodM,
      moderateM: moderateM,
    );
  }

  @override
  Future<void> setCoordinateFormat(CoordinateFormat format) async =>
      state = state.copyWith(coordinateFormat: format);
  @override
  Future<void> setAltitudeUnit(AltitudeUnit unit) async =>
      state = state.copyWith(altitudeUnit: unit);
  @override
  Future<void> setDistanceUnit(DistanceUnit unit) async =>
      state = state.copyWith(distanceUnit: unit);
  @override
  Future<void> setTimeFormat(TimeFormat format) async =>
      state = state.copyWith(timeFormat: format);
  @override
  Future<void> setDateFormat(DateFormatPreference format) async =>
      state = state.copyWith(dateFormat: format);
  @override
  Future<void> setFirstDayOfWeek(FirstDayOfWeek day) async =>
      state = state.copyWith(firstDayOfWeek: day);
  @override
  Future<void> setThemeMode(ThemeMode mode) async =>
      state = state.copyWith(themeMode: mode);
  @override
  Future<void> setThemePresetId(String presetId) async =>
      state = state.copyWith(themePresetId: presetId);
  @override
  Future<void> setLocale(String locale) async =>
      state = state.copyWith(locale: locale);
  @override
  Future<void> setPlaceNameLanguage(String code) async =>
      state = state.copyWith(placeNameLanguage: code);
  @override
  Future<void> setDefaultDiveType(String diveType) async =>
      state = state.copyWith(defaultDiveType: diveType);
  @override
  Future<void> setDefaultTankVolume(double volume) async =>
      state = state.copyWith(defaultTankVolume: volume);
  @override
  Future<void> setDefaultStartPressure(double pressure) async =>
      state = state.copyWith(defaultStartPressure: pressure);
  @override
  Future<void> setDefaultTankPreset(String? presetName) async =>
      state = state.copyWith(
        defaultTankPreset: presetName,
        clearDefaultTankPreset: presetName == null,
      );
  @override
  Future<void> setApplyDefaultTankToImports(bool value) async =>
      state = state.copyWith(applyDefaultTankToImports: value);
  @override
  Future<void> setSuggestRegulatorFromLastDive(bool value) async =>
      state = state.copyWith(suggestRegulatorFromLastDive: value);
  @override
  Future<void> setGfLow(int value) async =>
      state = state.copyWith(gfLow: value);
  @override
  Future<void> setGfHigh(int value) async =>
      state = state.copyWith(gfHigh: value);
  @override
  Future<void> setGradientFactors(int low, int high) async =>
      state = state.copyWith(gfLow: low, gfHigh: high);
  @override
  Future<void> setPpO2MaxWorking(double value) async =>
      state = state.copyWith(ppO2MaxWorking: value);
  @override
  Future<void> setPpO2MaxDeco(double value) async =>
      state = state.copyWith(ppO2MaxDeco: value);
  @override
  Future<void> setPpO2Limits(double working, double max) async =>
      state = state.copyWith(ppO2MaxWorking: working, ppO2MaxDeco: max);
  @override
  Future<void> setPpO2DecoBandsConfig({
    required bool bandsEnabled,
    required double band1,
    required double band2,
    required double band3,
    required bool maxO2DepthEnabled,
    required double maxO2DepthMeters,
  }) async => state = state.copyWith(
    ppO2DecoBandsEnabled: bandsEnabled,
    ppO2DecoBand1: band1,
    ppO2DecoBand2: band2,
    ppO2DecoBand3: band3,
    maxO2DepthEnabled: maxO2DepthEnabled,
    maxO2DepthMeters: maxO2DepthMeters,
  );
  @override
  Future<void> setPlannerBailoutGradientFactors({
    required bool enabled,
    required int low,
    required int high,
  }) async => state = state.copyWith(
    plannerBailoutGfEnabled: enabled,
    plannerBailoutGfLow: low,
    plannerBailoutGfHigh: high,
  );
  @override
  Future<void> setPlannerHypercapniaConfig({
    required bool enabled,
    required double factor,
    required int minutes,
  }) async => state = state.copyWith(
    plannerHypercapniaEnabled: enabled,
    plannerHypercapniaFactor: factor,
    plannerHypercapniaMinutes: minutes,
  );
  @override
  Future<void> setCcrPpO2Limits({
    required double setpointLow,
    required double setpointHigh,
    required double diluentModPpO2,
    double? setpointSwitchDepth,
  }) async => state = state.copyWith(
    ccrSetpointLow: setpointLow,
    ccrSetpointHigh: setpointHigh,
    ccrSetpointSwitchDepth: setpointSwitchDepth,
    ccrDiluentModPpO2: diluentModPpO2,
  );
  @override
  Future<void> setCcrAscentSetpointStages(List<SetpointStage> stages) async =>
      state = state.copyWith(ccrAscentSetpointStages: stages);
  @override
  Future<void> setCnsWarningThreshold(int value) async =>
      state = state.copyWith(cnsWarningThreshold: value);
  @override
  Future<void> setAscentRateThresholds({
    required double warning,
    required double critical,
  }) async => state = state.copyWith(
    ascentRateWarning: warning,
    ascentRateCritical: critical,
  );
  @override
  Future<void> setShowCeilingOnProfile(bool value) async =>
      state = state.copyWith(showCeilingOnProfile: value);
  @override
  Future<void> setShowDecoStopsOnProfile(bool value) async =>
      state = state.copyWith(showDecoStopsOnProfile: value);
  @override
  Future<void> setShowAscentRateColors(bool value) async =>
      state = state.copyWith(showAscentRateColors: value);
  @override
  Future<void> setShowNdlOnProfile(bool value) async =>
      state = state.copyWith(showNdlOnProfile: value);
  @override
  Future<void> setLastStopDepth(double value) async =>
      state = state.copyWith(lastStopDepth: value);
  @override
  Future<void> setDecoStopIncrement(double value) async =>
      state = state.copyWith(decoStopIncrement: value);
  @override
  Future<void> setPlannerDescentRate(double value) async =>
      state = state.copyWith(plannerDescentRate: value);
  @override
  Future<void> setPlannerAscentRate(double value) async =>
      state = state.copyWith(plannerAscentRate: value);
  @override
  Future<void> setPlannerIntermediateAscentRate(double value) async =>
      state = state.copyWith(plannerIntermediateAscentRate: value);
  @override
  Future<void> setPlannerShallowAscentRate(double value) async =>
      state = state.copyWith(plannerShallowAscentRate: value);
  @override
  Future<void> setPlannerFinalAscentRate(double value) async =>
      state = state.copyWith(plannerFinalAscentRate: value);
  @override
  Future<void> setPlannerGasSwitchStopSeconds(int value) async =>
      state = state.copyWith(plannerGasSwitchStopSeconds: value);
  @override
  Future<void> setPlannerSacBottom(double value) async =>
      state = state.copyWith(plannerSacBottom: value);
  @override
  Future<void> setPlannerSacDeco(double value) async =>
      state = state.copyWith(plannerSacDeco: value);
  @override
  Future<void> setPlannerSacStressedFactor(double value) async =>
      state = state.copyWith(plannerSacStressedFactor: value);
  @override
  Future<void> setPlannerBuddyFactor(double value) async =>
      state = state.copyWith(plannerBuddyFactor: value);
  @override
  Future<void> setPlannerProblemSolvingMinutes(int value) async =>
      state = state.copyWith(plannerProblemSolvingMinutes: value);
  @override
  Future<void> setPlannerBestMixEndMeters(double value) async =>
      state = state.copyWith(plannerBestMixEndMeters: value);
  @override
  Future<void> setPlannerDeviationDepthDelta(double value) async =>
      state = state.copyWith(plannerDeviationDepthDelta: value);
  @override
  Future<void> setPlannerDeviationTimeMinutes(int value) async =>
      state = state.copyWith(plannerDeviationTimeMinutes: value);
  @override
  Future<void> setPlannerBatteryReserveFraction(double value) async =>
      state = state.copyWith(plannerBatteryReserveFraction: value);
  @override
  Future<void> setPlannerWalkSpeedMps(double value) async =>
      state = state.copyWith(plannerWalkSpeedMps: value);
  @override
  Future<void> setPlannerScrInjectionRate(double value) async =>
      state = state.copyWith(plannerScrInjectionRate: value);
  @override
  Future<void> setPlannerScrVo2(double value) async =>
      state = state.copyWith(plannerScrVo2: value);
  @override
  Future<void> setPlannerPscrVo2(double value) async =>
      state = state.copyWith(plannerPscrVo2: value);
  @override
  Future<void> setPlannerTurnPressureRule(
    domain.TurnPressureRule? value,
  ) async => state = state.copyWith(
    plannerTurnPressureRule: value,
    clearPlannerTurnPressureRule: value == null,
  );
  @override
  Future<void> setPlannerTurnPressureFraction(double? value) async =>
      state = state.copyWith(
        plannerTurnPressureFraction: value,
        clearPlannerTurnPressureFraction: value == null,
      );
  @override
  Future<void> setPlannerAirBreakO2Seconds(int? value) async =>
      state = state.copyWith(
        plannerAirBreakO2Seconds: value,
        clearPlannerAirBreakO2Seconds: value == null,
      );
  @override
  Future<void> setPlannerAirBreakBreakSeconds(int? value) async =>
      state = state.copyWith(
        plannerAirBreakBreakSeconds: value,
        clearPlannerAirBreakBreakSeconds: value == null,
      );
  @override
  Future<void> setPlannerAirBreakPolicy({
    int? o2Seconds,
    int? breakSeconds,
  }) async => state = state.copyWith(
    plannerAirBreakO2Seconds: o2Seconds,
    clearPlannerAirBreakO2Seconds: o2Seconds == null,
    plannerAirBreakBreakSeconds: breakSeconds,
    clearPlannerAirBreakBreakSeconds: breakSeconds == null,
  );
  @override
  Future<void> setPlannerReservePressure(double value) async =>
      state = state.copyWith(plannerReservePressure: value);
  @override
  Future<void> setPscrRatio(double value) async =>
      state = state.copyWith(pscrRatio: value);
  @override
  Future<void> setO2Narcotic(bool value) async =>
      state = state.copyWith(o2Narcotic: value);
  @override
  Future<void> setEndLimit(double value) async =>
      state = state.copyWith(endLimit: value);
  @override
  Future<void> setTrendGapThreshold(TrendGapThreshold value) async =>
      state = state.copyWith(trendGapThreshold: value);
  @override
  Future<void> setChecklistRecheckPause(ChecklistRecheckPause value) async =>
      state = state.copyWith(checklistRecheckPause: value);
  @override
  Future<void> setEquipmentDefaultStatuses(Set<EquipmentStatus> value) async {
    if (value.isEmpty) return;
    state = state.copyWith(equipmentDefaultStatuses: value);
  }

  @override
  Future<void> setEquipmentDefaultStatusIncluded(
    EquipmentStatus status,
    bool included,
  ) async {
    final current = state.equipmentDefaultStatuses;
    final next = included ? {...current, status} : current.difference({status});
    if (next.isNotEmpty) {
      state = state.copyWith(equipmentDefaultStatuses: next);
    }
  }

  @override
  Future<void> setProfileMetricColor(
    ProfileMetric metric,
    Color? color,
  ) async => state = state.copyWith(
    profileMetricColors: state.profileMetricColors.withColor(metric, color),
  );
  @override
  Future<void> resetProfileMetricColors() async => state = state.copyWith(
    profileMetricColors: ProfileMetricColorOverrides.none,
  );
  @override
  Future<void> setIcdWarningsEnabled(bool value) async =>
      state = state.copyWith(icdWarningsEnabled: value);
  @override
  Future<void> setAscentGasSet(AscentGasSet value) async =>
      state = state.copyWith(ascentGasSet: value);
  @override
  Future<void> setDefaultNdlSource(MetricDataSource value) async =>
      state = state.copyWith(defaultNdlSource: value);
  @override
  Future<void> setDefaultDecoStopSource(MetricDataSource value) async =>
      state = state.copyWith(defaultDecoStopSource: value);
  @override
  Future<void> setDefaultTtsSource(MetricDataSource value) async =>
      state = state.copyWith(defaultTtsSource: value);
  @override
  Future<void> setDefaultCnsSource(MetricDataSource value) async =>
      state = state.copyWith(defaultCnsSource: value);
  @override
  Future<void> setCnsCalculationMethod(CnsCalculationMethod value) async =>
      state = state.copyWith(cnsCalculationMethod: value);
  @override
  Future<void> setCardColorAttribute(CardColorAttribute attribute) async =>
      state = state.copyWith(cardColorAttribute: attribute);
  @override
  Future<void> setDiveListViewMode(ListViewMode mode) async =>
      state = state.copyWith(diveListViewMode: mode);
  @override
  Future<void> setSiteListViewMode(ListViewMode mode) async =>
      state = state.copyWith(siteListViewMode: mode);
  @override
  Future<void> setTripListViewMode(ListViewMode mode) async =>
      state = state.copyWith(tripListViewMode: mode);
  @override
  Future<void> setEquipmentListViewMode(ListViewMode mode) async =>
      state = state.copyWith(equipmentListViewMode: mode);
  @override
  Future<void> setBuddyListViewMode(ListViewMode mode) async =>
      state = state.copyWith(buddyListViewMode: mode);
  @override
  Future<void> setDiveCenterListViewMode(ListViewMode mode) async =>
      state = state.copyWith(diveCenterListViewMode: mode);
  @override
  Future<void> setCertificationListViewMode(ListViewMode mode) async =>
      state = state.copyWith(certificationListViewMode: mode);
  @override
  Future<void> setCourseListViewMode(ListViewMode mode) async =>
      state = state.copyWith(courseListViewMode: mode);
  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);
  @override
  Future<void> setMapSeamarks(bool value) async =>
      state = state.copyWith(mapSeamarks: value);
  @override
  Future<void> setMapNoaaCharts(bool value) async =>
      state = state.copyWith(mapNoaaCharts: value);
  @override
  Future<void> setSiteMatchSensitivity(SiteMatchSensitivity value) async =>
      state = state.copyWith(siteMatchSensitivity: value);
  @override
  Future<void> setAutoAssignSiteOnDownload(bool value) async =>
      state = state.copyWith(autoAssignSiteOnDownload: value);
  @override
  Future<void> setUsePhoneLocationForSite(bool value) async =>
      state = state.copyWith(usePhoneLocationForSite: value);
  @override
  Future<void> setTrimTankPressureAtSurfacing(bool value) async =>
      state = state.copyWith(trimTankPressureAtSurfacing: value);
  @override
  Future<void> setDownloadsFollowComputerOwner(bool value) async =>
      state = state.copyWith(downloadsFollowComputerOwner: value);
  @override
  Future<void> setOmitUnusedOcGases(bool value) async =>
      state = state.copyWith(omitUnusedOcGases: value);
  @override
  Future<void> setCardColorGradientPreset(String preset) async =>
      state = state.copyWith(cardColorGradientPreset: preset);
  @override
  Future<void> setCardColorGradientCustom(int start, int end) async =>
      state = state.copyWith(
        cardColorGradientPreset: 'custom',
        cardColorGradientStart: start,
        cardColorGradientEnd: end,
      );
  @override
  Future<void> setShowMapBackgroundOnDiveCards(bool value) async =>
      state = state.copyWith(showMapBackgroundOnDiveCards: value);
  @override
  Future<void> setShowPhotoBackgroundOnDiveCards(bool value) async =>
      state = state.copyWith(showPhotoBackgroundOnDiveCards: value);
  @override
  Future<void> setCardPhotoOverlayDark(double value) async =>
      state = state.copyWith(cardPhotoOverlayDark: value);
  @override
  Future<void> setCardPhotoOverlayLight(double value) async =>
      state = state.copyWith(cardPhotoOverlayLight: value);
  @override
  Future<void> setGroupTripsInDiveList(bool value) async =>
      state = state.copyWith(groupTripsInDiveList: value);
  @override
  Future<void> setAutoTagImports(bool value) async =>
      state = state.copyWith(autoTagImports: value);
  @override
  Future<void> setShowMapBackgroundOnSiteCards(bool value) async =>
      state = state.copyWith(showMapBackgroundOnSiteCards: value);
  @override
  Future<void> setShowCountryFlags(bool value) async =>
      state = state.copyWith(showCountryFlags: value);
  @override
  Future<void> setShowDiveCountryFlags(bool value) async =>
      state = state.copyWith(showDiveCountryFlags: value);
  @override
  Future<void> setShowBuddyCountryFlags(bool value) async =>
      state = state.copyWith(showBuddyCountryFlags: value);
  @override
  Future<void> setShowTripCountryFlags(bool value) async =>
      state = state.copyWith(showTripCountryFlags: value);
  @override
  Future<void> setAutoTripCover(bool value) async =>
      state = state.copyWith(autoTripCover: value);
  @override
  Future<void> setShowDiveCenterCountryFlags(bool value) async =>
      state = state.copyWith(showDiveCenterCountryFlags: value);
  @override
  Future<void> setTissueColorScheme(TissueColorScheme scheme) async =>
      state = state.copyWith(tissueColorScheme: scheme);
  @override
  Future<void> setTissueVizMode(TissueVizMode mode) async =>
      state = state.copyWith(tissueVizMode: mode);
  @override
  Future<void> setShowMaxDepthMarker(bool value) async =>
      state = state.copyWith(showMaxDepthMarker: value);
  @override
  Future<void> setPinProfileOnScroll(bool value) async =>
      state = state.copyWith(pinProfileOnScroll: value);
  @override
  Future<void> setShowPressureThresholdMarkers(bool value) async =>
      state = state.copyWith(showPressureThresholdMarkers: value);
  @override
  Future<void> setShowDetailsPaneForSection(
    String sectionKey,
    bool value,
  ) async {}
  @override
  Future<void> setMetric() async => state = state.copyWith(
    depthUnit: DepthUnit.meters,
    temperatureUnit: TemperatureUnit.celsius,
    pressureUnit: PressureUnit.bar,
    volumeUnit: VolumeUnit.liters,
    weightUnit: WeightUnit.kilograms,
  );
  @override
  Future<void> setImperial() async => state = state.copyWith(
    depthUnit: DepthUnit.feet,
    temperatureUnit: TemperatureUnit.fahrenheit,
    pressureUnit: PressureUnit.psi,
    volumeUnit: VolumeUnit.cubicFeet,
    weightUnit: WeightUnit.pounds,
  );
  @override
  Future<void> setNotificationsEnabled(bool value) async =>
      state = state.copyWith(notificationsEnabled: value);
  @override
  Future<void> setServiceReminderDays(List<int> days) async =>
      state = state.copyWith(serviceReminderDays: days);
  @override
  Future<void> setReminderTime(TimeOfDay time) async =>
      state = state.copyWith(reminderTime: time);
  @override
  Future<void> setTripServiceLeadDays(int days) async =>
      state = state.copyWith(tripServiceLeadDays: days);
  @override
  Future<void> toggleReminderDay(int days) async {
    final current = List<int>.from(state.serviceReminderDays);
    if (current.contains(days)) {
      if (current.length > 1) {
        current.remove(days);
      }
    } else {
      current.add(days);
    }
    state = state.copyWith(serviceReminderDays: current);
  }

  @override
  Future<void> setDefaultRightAxisMetric(dynamic metric) async =>
      state = state.copyWith(defaultRightAxisMetric: metric);
  @override
  Future<void> setDefaultShowTemperature(bool value) async =>
      state = state.copyWith(defaultShowTemperature: value);
  @override
  Future<void> setDefaultShowPressure(bool value) async =>
      state = state.copyWith(defaultShowPressure: value);
  @override
  Future<void> setDefaultShowHeartRate(bool value) async =>
      state = state.copyWith(defaultShowHeartRate: value);
  @override
  Future<void> setDefaultShowSac(bool value) async =>
      state = state.copyWith(defaultShowSac: value);
  @override
  Future<void> setDefaultShowEvents(bool value) async =>
      state = state.copyWith(defaultShowEvents: value);
  @override
  Future<void> setDefaultShowGasSwitchMarkers(bool value) async =>
      state = state.copyWith(defaultShowGasSwitchMarkers: value);
  @override
  Future<void> setDefaultShowLateGasSwitches(bool value) async =>
      state = state.copyWith(defaultShowLateGasSwitches: value);
  @override
  Future<void> setDefaultShowPpO2(bool value) async =>
      state = state.copyWith(defaultShowPpO2: value);
  @override
  Future<void> setDefaultShowPpN2(bool value) async =>
      state = state.copyWith(defaultShowPpN2: value);
  @override
  Future<void> setDefaultShowPpHe(bool value) async =>
      state = state.copyWith(defaultShowPpHe: value);
  @override
  Future<void> setDefaultShowGasDensity(bool value) async =>
      state = state.copyWith(defaultShowGasDensity: value);
  @override
  Future<void> setDefaultShowGf(bool value) async =>
      state = state.copyWith(defaultShowGf: value);
  @override
  Future<void> setDefaultShowSurfaceGf(bool value) async =>
      state = state.copyWith(defaultShowSurfaceGf: value);
  @override
  Future<void> setDefaultShowMeanDepth(bool value) async =>
      state = state.copyWith(defaultShowMeanDepth: value);
  @override
  Future<void> setDefaultShowTts(bool value) async =>
      state = state.copyWith(defaultShowTts: value);
  @override
  Future<void> setDefaultShowCns(bool value) async =>
      state = state.copyWith(defaultShowCns: value);
  @override
  Future<void> setDefaultShowOtu(bool value) async =>
      state = state.copyWith(defaultShowOtu: value);
  @override
  Future<void> setDefaultShowO2CellMv(bool value) async =>
      state = state.copyWith(defaultShowO2CellMv: value);

  @override
  Future<void> setDefaultShowCounterdiffusion(bool value) async =>
      state = state.copyWith(defaultShowCounterdiffusion: value);

  @override
  Future<void> setDefaultShowBuoyancy(bool value) async =>
      state = state.copyWith(defaultShowBuoyancy: value);

  @override
  Future<void> setDefaultShowAveloBuoyancy(bool value) async =>
      state = state.copyWith(defaultShowAveloBuoyancy: value);

  @override
  Future<void> setDefaultShowAveloGasRemaining(bool value) async =>
      state = state.copyWith(defaultShowAveloGasRemaining: value);

  @override
  Future<void> setDefaultShowComputerRmv(bool value) async =>
      state = state.copyWith(defaultShowComputerRmv: value);

  @override
  Future<void> setDefaultShowDecoZone(bool value) async =>
      state = state.copyWith(defaultShowDecoZone: value);

  @override
  Future<void> setDefaultShowTrim(bool value) async =>
      state = state.copyWith(defaultShowTrim: value);

  @override
  Future<void> setO2CellUnit(O2CellUnit value) async =>
      state = state.copyWith(o2CellUnit: value);

  @override
  Future<void> setCounterdiffusionShowAll(bool value) async =>
      state = state.copyWith(counterdiffusionShowAll: value);

  @override
  Future<void> setHapticFeedbackEnabled(bool value) async =>
      state = state.copyWith(hapticFeedbackEnabled: value);

  @override
  Future<void> setDefaultShowGtr(bool value) async =>
      state = state.copyWith(defaultShowGtr: value);

  @override
  Future<void> setDefaultGtrSource(MetricDataSource value) async =>
      state = state.copyWith(defaultGtrSource: value);

  @override
  Future<void> setGtrReservePressure(double value) async =>
      state = state.copyWith(gtrReservePressure: value);
  @override
  Future<void> setDefaultShowEstimatedTankPressure(bool value) async =>
      state = state.copyWith(defaultShowEstimatedTankPressure: value);
  @override
  Future<void> setShowDataSourceBadges(bool value) async =>
      state = state.copyWith(showDataSourceBadges: value);
  @override
  Future<void> setShowDiveFigure(bool value) async =>
      state = state.copyWith(showDiveFigure: value);
  @override
  Future<void> setShowModeledBuoyancy(bool value) async =>
      state = state.copyWith(showModeledBuoyancy: value);
  @override
  Future<void> setAutoColorCorrection(bool value) async =>
      state = state.copyWith(autoColorCorrection: value);
  @override
  Future<void> acceptPlanningDisclaimer() async =>
      state = state.copyWith(hasAcceptedPlanningDisclaimer: true);
  @override
  Future<void> setShowProfilePanelInTableView(bool value) async =>
      state = state.copyWith(showProfilePanelInTableView: value);
  @override
  Future<void> setDiveDetailSections(
    List<DiveDetailSectionConfig> sections,
  ) async => state = state.copyWith(diveDetailSections: sections);
  @override
  Future<void> reorderDiveDetailSections(
    List<DiveDetailSectionConfig> sections,
  ) async => state = state.copyWith(
    diveDetailSections: sections,
    diveDetailOrderCustomised: true,
  );
  @override
  Future<void> resetDiveDetailSections() async =>
      state = state.copyWith(clearDiveDetailSections: true);
  @override
  Future<void> setDiveDetailLayout(DiveDetailLayout layout) async =>
      state = state.copyWith(diveDetailLayout: layout);

  @override
  Future<void> setDiveDetailSectionExpanded(
    DiveDetailSectionId id,
    bool expanded,
  ) async {
    state = state.copyWith(
      diveDetailSections: [
        for (final section in state.diveDetailSections)
          section.id == id ? section.copyWith(expanded: expanded) : section,
      ],
    );
  }

  @override
  Future<void> setSiteDetailSections(
    List<SiteDetailSectionConfig> sections,
  ) async => state = state.copyWith(siteDetailSections: sections);

  @override
  Future<void> resetSiteDetailSections() async =>
      state = state.copyWith(clearSiteDetailSections: true);

  @override
  Future<void> setEquipmentDetailSections(
    List<EquipmentDetailSectionConfig> sections,
  ) async => state = state.copyWith(equipmentDetailSections: sections);

  @override
  Future<void> resetEquipmentDetailSections() async =>
      state = state.copyWith(clearEquipmentDetailSections: true);

  @override
  Future<void> changeEquipmentTypeSections(
    EquipmentTypeSections Function(EquipmentTypeSections current) change,
  ) async => state = state.copyWith(
    equipmentTypeSections: change(state.equipmentTypeSections),
  );

  @override
  Future<void> setDiveTypeOrder(List<String> ids) async =>
      state = state.copyWith(diveTypeOrder: ids);

  @override
  Future<void> resetDiveTypeOrder() async =>
      state = state.copyWith(clearDiveTypeOrder: true);

  @override
  Future<void> setDiveRoleOrder(List<String> ids) async =>
      state = state.copyWith(diveRoleOrder: List.unmodifiable(ids));

  @override
  Future<void> resetDiveRoleOrder() async =>
      state = state.copyWith(clearDiveRoleOrder: true);

  @override
  Future<void> setSiteDetailLayout(DiveDetailLayout layout) async =>
      state = state.copyWith(siteDetailLayout: layout);

  @override
  Future<void> setSiteDetailSectionExpanded(
    SiteDetailSectionId id,
    bool expanded,
  ) async {
    state = state.copyWith(
      siteDetailSections: [
        for (final section in state.siteDetailSections)
          section.id == id ? section.copyWith(expanded: expanded) : section,
      ],
    );
  }

  @override
  Future<void> setProfileMetricsFollowViewport(bool value) async =>
      state = state.copyWith(profileMetricsFollowViewport: value);

  @override
  Future<void> setMarineLifeNamingLevel(String id) async =>
      state = state.copyWith(marineLifeNamingLevel: id);

  @override
  Future<void> setProfileZoomMode(ProfileZoomMode mode) async =>
      state = state.copyWith(
        profileZoomTimeOnly: mode == ProfileZoomMode.timeOnly,
        profileMetricsFollowViewport: mode == ProfileZoomMode.timeOnly
            ? state.profileMetricsFollowViewport
            : mode == ProfileZoomMode.keepOverlaysInView,
      );

  @override
  Future<void> setPerdixOverlayEnabled(bool value) async =>
      state = state.copyWith(perdixOverlayEnabled: value);

  @override
  Future<void> setPerdixOverlayPosition(double x, double y) async =>
      state = state.copyWith(
        // Mirror SettingsNotifier: clamp to the 0..1 fraction contract and
        // canonicalize non-finite values to the top-right default corner.
        perdixOverlayX: x.isFinite ? x.clamp(0.0, 1.0) : 1.0,
        perdixOverlayY: y.isFinite ? y.clamp(0.0, 1.0) : 0.0,
      );
}

/// Mock CurrentDiverIdNotifier that doesn't access the database.
class _MockCurrentDiverIdNotifier extends StateNotifier<String?>
    implements CurrentDiverIdNotifier {
  _MockCurrentDiverIdNotifier() : super(null);

  @override
  Future<void> setCurrentDiver(String id) async {
    state = id;
  }

  @override
  Future<void> clearCurrentDiver() async {
    state = null;
  }
}

/// Mock DiverListNotifier that doesn't access the database.
class _MockDiverListNotifier extends StateNotifier<AsyncValue<List<Diver>>>
    implements DiverListNotifier {
  _MockDiverListNotifier() : super(const AsyncValue.data([]));

  @override
  Future<void> refresh() async {}
  @override
  Future<Diver> addDiver(Diver diver) async => diver;
  @override
  Future<void> updateDiver(Diver diver) async {}
  @override
  Future<DeleteDiverResult> deleteDiver(String id) async {
    return const DeleteDiverResult(
      reassignedTripsCount: 0,
      reassignedSitesCount: 0,
    );
  }

  @override
  Future<void> setAsDefault(String id) async {}
}

/// Creates a minimal [Diver] with the given [id].
Diver _makeDiver(String id) => Diver(
  id: id,
  name: 'Diver $id',
  isDefault: false,
  createdAt: DateTime(2024),
  updatedAt: DateTime(2024),
);

void main() {
  late SharedPreferences prefs;
  late LogFileService logFileService;
  late Directory tempDir;
  late _FakeAppSettingsRepository fakeAppSettings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    tempDir = Directory.systemTemp.createTempSync('settings_shared_data_test_');
    logFileService = LogFileService(logDirectory: tempDir.path);
    await logFileService.initialize();
    fakeAppSettings = _FakeAppSettingsRepository();
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// Helper that wraps a widget with the required ProviderScope and
  /// MaterialApp, with a forced mobile (400px) width to avoid GoRouter
  /// dependency in MasterDetailScaffold.
  Widget buildTestWidget(
    Widget child, {
    List<Diver> divers = const [],
    bool shareByDefault = false,
  }) {
    fakeAppSettings = _FakeAppSettingsRepository();
    // Set the initial shareByDefault value by overriding the internal field.
    // The fake exposes it as a field so we can simply set it directly.
    // ignore: prefer_final_fields - test helper mutable state
    fakeAppSettings._shareByDefault = shareByDefault;

    return MediaQuery(
      data: const MediaQueryData(size: Size(400, 800)),
      child: ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          logFileServiceProvider.overrideWithValue(logFileService),
          settingsProvider.overrideWith((ref) => _MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => _MockCurrentDiverIdNotifier(),
          ),
          currentDiverProvider.overrideWith((ref) async => null),
          diverListNotifierProvider.overrideWith(
            (ref) => _MockDiverListNotifier(),
          ),
          allDiversProvider.overrideWith((ref) async => divers),
          appSettingsRepositoryProvider.overrideWithValue(fakeAppSettings),
          shareByDefaultProvider.overrideWith(
            (ref) async => fakeAppSettings.getShareByDefault(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      ),
    );
  }

  group('Settings page - Shared data section', () {
    testWidgets('hidden when only one diver', (tester) async {
      final oneDiver = [_makeDiver('diver-1')];
      await tester.pumpWidget(
        buildTestWidget(const SettingsPage(), divers: oneDiver),
      );
      await tester.pumpAndSettle();

      // Scroll through the whole list and confirm "Shared data" is absent.
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('About'),
        50.0,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();

      expect(find.text('Shared data'), findsNothing);
    });

    testWidgets('visible when 2+ divers, showing title and three items', (
      tester,
    ) async {
      final twoDivers = [_makeDiver('diver-1'), _makeDiver('diver-2')];
      await tester.pumpWidget(
        buildTestWidget(const SettingsPage(), divers: twoDivers),
      );
      await tester.pumpAndSettle();

      // Scroll until the Shared data section tile is visible.
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Shared data'),
        50.0,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();

      expect(find.text('Shared data'), findsOneWidget);
    });

    testWidgets(
      'toggling the default switch persists via AppSettingsRepository',
      (tester) async {
        final twoDivers = [_makeDiver('diver-1'), _makeDiver('diver-2')];
        await tester.pumpWidget(
          buildTestWidget(
            const SettingsPage(),
            divers: twoDivers,
            shareByDefault: false,
          ),
        );
        await tester.pumpAndSettle();

        // Navigate into the Shared data detail section via query-param approach:
        // pump a fresh widget targeting the section content directly.
        await tester.pumpWidget(
          buildTestWidget(
            const SharedDataSectionContent(),
            divers: twoDivers,
            shareByDefault: false,
          ),
        );
        await tester.pumpAndSettle();

        // The SwitchListTile for "Share new sites and trips by default" should
        // be visible and initially off.
        expect(
          find.text('Share new sites and trips by default'),
          findsOneWidget,
        );
        final switchFinder = find.byType(SwitchListTile);
        expect(switchFinder, findsOneWidget);

        // Verify the initial value is false (switch is off).
        final tile = tester.widget<SwitchListTile>(switchFinder);
        expect(tile.value, isFalse);

        // Tap the switch.
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        // The fake repository should have been called with true.
        expect(fakeAppSettings.setShareByDefaultCalled, isTrue);
        expect(fakeAppSettings.lastSetValue, isTrue);
      },
    );

    testWidgets(
      'bulk-share equipment: pick profiles, share, see snackbar with count',
      (tester) async {
        final twoDivers = [_makeDiver('diver-1'), _makeDiver('diver-2')];
        final fakeShares = _FakeShareRepository();
        const mine = [
          EquipmentItem(
            id: 'e1',
            diverId: 'diver-1',
            name: 'BCD',
            type: EquipmentType.bcd,
          ),
          EquipmentItem(
            id: 'e2',
            diverId: 'diver-1',
            name: 'Reg',
            type: EquipmentType.regulator,
          ),
          EquipmentItem(
            id: 'e3',
            diverId: 'diver-2',
            name: 'Their mask',
            type: EquipmentType.mask,
          ),
          // Not shared by Share all, so not in its number (#3326).
          EquipmentItem(
            id: 'e4',
            diverId: 'diver-1',
            name: 'Rental wing',
            type: EquipmentType.bcd,
            status: EquipmentStatus.rental,
            isActive: false,
          ),
        ];
        fakeAppSettings = _FakeAppSettingsRepository();
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(400, 800)),
            child: ProviderScope(
              overrides: [
                sharedPreferencesProvider.overrideWithValue(prefs),
                logFileServiceProvider.overrideWithValue(logFileService),
                settingsProvider.overrideWith((ref) => _MockSettingsNotifier()),
                currentDiverIdProvider.overrideWith(
                  (ref) =>
                      _MockCurrentDiverIdNotifier()..setCurrentDiver('diver-1'),
                ),
                validatedCurrentDiverIdProvider.overrideWith(
                  (ref) async => 'diver-1',
                ),
                currentDiverProvider.overrideWith((ref) async => null),
                diverListNotifierProvider.overrideWith(
                  (ref) => _MockDiverListNotifier(),
                ),
                allDiversProvider.overrideWith((ref) async => twoDivers),
                appSettingsRepositoryProvider.overrideWithValue(
                  fakeAppSettings,
                ),
                shareByDefaultProvider.overrideWith(
                  (ref) async => fakeAppSettings.getShareByDefault(),
                ),
                allEquipmentProvider.overrideWith((ref) async => mine),
                equipmentShareRepositoryProvider.overrideWithValue(fakeShares),
              ],
              child: const MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(body: SharedDataSectionContent()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Share all my equipment...'));
        await tester.pumpAndSettle();
        expect(
          find.text('Share your 2 items with the profiles you choose.'),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(CheckboxListTile, 'Diver diver-1'),
          findsNothing,
        );
        await tester.tap(find.text('Diver diver-2'));
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Share'));
        await tester.pumpAndSettle();

        expect(fakeShares.call?.ownerId, 'diver-1');
        expect(fakeShares.call?.diverIds, ['diver-2']);
        expect(find.text('Shared 2 items'), findsOneWidget);
      },
    );

    testWidgets('bulk-share sites: tap, confirm, see snackbar with count', (
      tester,
    ) async {
      final twoDivers = [_makeDiver('diver-1'), _makeDiver('diver-2')];

      // Three private sites owned by diver-1.
      final fakeSiteRepo = _FakeSiteRepository(
        sites: [
          const domain.DiveSite(id: 's1', name: 'Site 1', diverId: 'diver-1'),
          const domain.DiveSite(id: 's2', name: 'Site 2', diverId: 'diver-1'),
          const domain.DiveSite(id: 's3', name: 'Site 3', diverId: 'diver-1'),
        ],
      );
      final itemShares = FakeItemShares();

      Widget buildWithBulkShare(Widget child) {
        fakeAppSettings = _FakeAppSettingsRepository();
        return MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              logFileServiceProvider.overrideWithValue(logFileService),
              settingsProvider.overrideWith((ref) => _MockSettingsNotifier()),
              currentDiverIdProvider.overrideWith(
                (ref) =>
                    _MockCurrentDiverIdNotifier()..setCurrentDiver('diver-1'),
              ),
              validatedCurrentDiverIdProvider.overrideWith(
                (ref) async => 'diver-1',
              ),
              currentDiverProvider.overrideWith((ref) async => null),
              diverListNotifierProvider.overrideWith(
                (ref) => _MockDiverListNotifier(),
              ),
              allDiversProvider.overrideWith((ref) async => twoDivers),
              appSettingsRepositoryProvider.overrideWithValue(fakeAppSettings),
              shareByDefaultProvider.overrideWith(
                (ref) async => fakeAppSettings.getShareByDefault(),
              ),
              siteRepositoryProvider.overrideWithValue(fakeSiteRepo),
              itemSharesRepositoryProvider.overrideWithValue(itemShares),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: child,
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildWithBulkShare(const Scaffold(body: SharedDataSectionContent())),
      );
      await tester.pumpAndSettle();

      // Tap "Share all my sites...".
      final siteTile = find.text('Share all my sites...');
      expect(siteTile, findsOneWidget);
      await tester.tap(siteTile);
      await tester.pumpAndSettle();

      // The picker says how many sites and how to change one later.
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.text(
          'Choose who sees all 3 of your sites. To change one site later, '
          'edit it and tap Shared with.',
        ),
        findsOneWidget,
      );

      // Choose the other profile, then Share.
      await tester.tap(find.text('Diver diver-2'));
      await tester.pump();
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      await tester.pump();

      // Every owned site gains the profile; nothing is taken away.
      final (ids, added) = itemShares.addCalls.single;
      expect(ids, ['s1', 's2', 's3']);
      expect(added, const ItemSharing(profileIds: {'diver-2'}));
      expect(find.text('Shared 3 items'), findsOneWidget);
    });

    testWidgets('bulk-share trips: tap, confirm, see snackbar with count', (
      tester,
    ) async {
      final twoDivers = [_makeDiver('diver-1'), _makeDiver('diver-2')];
      final now = DateTime(2024);

      // Two private trips owned by diver-1.
      final fakeTripRepo = _FakeTripRepository(
        tripList: [
          trips.Trip(
            id: 't1',
            name: 'Trip 1',
            startDate: now,
            endDate: now,
            createdAt: now,
            updatedAt: now,
            diverId: 'diver-1',
          ),
          trips.Trip(
            id: 't2',
            name: 'Trip 2',
            startDate: now,
            endDate: now,
            createdAt: now,
            updatedAt: now,
            diverId: 'diver-1',
          ),
        ],
      );
      final itemShares = FakeItemShares();

      Widget buildWithBulkShare(Widget child) {
        fakeAppSettings = _FakeAppSettingsRepository();
        return MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              logFileServiceProvider.overrideWithValue(logFileService),
              settingsProvider.overrideWith((ref) => _MockSettingsNotifier()),
              currentDiverIdProvider.overrideWith(
                (ref) =>
                    _MockCurrentDiverIdNotifier()..setCurrentDiver('diver-1'),
              ),
              validatedCurrentDiverIdProvider.overrideWith(
                (ref) async => 'diver-1',
              ),
              currentDiverProvider.overrideWith((ref) async => null),
              diverListNotifierProvider.overrideWith(
                (ref) => _MockDiverListNotifier(),
              ),
              allDiversProvider.overrideWith((ref) async => twoDivers),
              appSettingsRepositoryProvider.overrideWithValue(fakeAppSettings),
              shareByDefaultProvider.overrideWith(
                (ref) async => fakeAppSettings.getShareByDefault(),
              ),
              tripRepositoryProvider.overrideWithValue(fakeTripRepo),
              itemSharesRepositoryProvider.overrideWithValue(itemShares),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: child,
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildWithBulkShare(const Scaffold(body: SharedDataSectionContent())),
      );
      await tester.pumpAndSettle();

      // Tap "Share all my trips...".
      final tripTile = find.text('Share all my trips...');
      expect(tripTile, findsOneWidget);
      await tester.tap(tripTile);
      await tester.pumpAndSettle();

      // The picker says how many trips and how to change one later.
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.text(
          'Choose who sees all 2 of your trips. To change one trip later, '
          'edit it and tap Shared with.',
        ),
        findsOneWidget,
      );

      // Choose Everyone, then Share.
      await tester.tap(find.text('Everyone'));
      await tester.pump();
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      await tester.pump();

      final (ids, added) = itemShares.addCalls.single;
      expect(ids, ['t1', 't2']);
      expect(added, ItemSharing.all);
      expect(find.text('Shared 2 items'), findsOneWidget);
    });
  });
}
