import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain
    show TurnPressureRule;
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric_color_overrides.dart';
import 'package:submersion/features/dive_types/domain/favourite_dive_types.dart';
import 'package:flutter/material.dart' hide Visibility;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: implementation_imports
import 'package:riverpod/src/framework.dart' as riverpod show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/insights/domain/trend_gap_threshold.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/data/services/nfc_tag_service.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/passport_link_dispatcher.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/insights/domain/observations/observation_rule_id.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/equipment_type_sections.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_color_schemes.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/media/data/services/subscription_poller_scheduler.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/features/settings/data/data_facts_repository.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/domain/list_arrangements.dart';
import 'package:submersion/features/settings/presentation/providers/data_health_providers.dart';
import 'package:submersion/features/settings/presentation/providers/data_row_status_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_day_weather.dart';
import 'package:submersion/features/trips/presentation/providers/trip_day_weather_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/core/constants/o2_cell_unit.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/providers/document_providers.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/features/demo_mode/domain/demo_manifest.dart';
import 'package:submersion/core/services/nearby/nearby_link_manager.dart';
import 'package:submersion/features/settings/presentation/providers/nearby_providers.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';

import '../features/lake_map/presentation/lake_map_fixtures.dart'
    show lakeCoverage;
import '../support/fake_nearby_link_manager.dart';

typedef Override = riverpod.Override;

/// Mock SettingsNotifier that doesn't access the database
class MockSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  MockSettingsNotifier([AppSettings? initial])
    : super(initial ?? const AppSettings());

  @override
  Future<void> reload() async {}

  /// Already "loaded": the mock's state is supplied up front, so nothing
  /// awaits a database read.
  @override
  Future<void> get initialLoad async {}

  @override
  Future<void> get settingsLoaded async {}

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
  Future<void> setAltitudeUnit(AltitudeUnit unit) async =>
      state = state.copyWith(altitudeUnit: unit);
  @override
  Future<void> setDistanceUnit(DistanceUnit unit) async =>
      state = state.copyWith(distanceUnit: unit);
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
  Future<void> setCoordinateFormat(CoordinateFormat format) async =>
      state = state.copyWith(coordinateFormat: format);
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
  Future<void> setAccentNavIcons(bool value) async =>
      state = state.copyWith(accentNavIcons: value);
  @override
  Future<void> setAccentSectionHeaders(bool value) async =>
      state = state.copyWith(accentSectionHeaders: value);
  @override
  Future<void> setAccentListIcons(bool value) async =>
      state = state.copyWith(accentListIcons: value);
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
        hiddenTankPresetIds: {
          for (final name in state.hiddenTankPresetIds)
            if (name != presetName && name != state.defaultTankPreset) name,
        },
      );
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
  Future<void> setDiveTypeOrder(List<String> ids) async =>
      state = state.copyWith(diveTypeOrder: List.unmodifiable(ids));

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
  Future<void> setEmergencyRegion(String? countryCode) async =>
      state = countryCode == null
      ? state.copyWith(clearEmergencyRegion: true)
      : state.copyWith(emergencyRegion: countryCode);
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
  Future<void> toggleGroupTripsInDiveList() async =>
      state = state.copyWith(groupTripsInDiveList: !state.groupTripsInDiveList);
  @override
  Future<void> updateListArrangements(
    ListArrangements Function(ListArrangements current) change,
  ) async =>
      state = state.copyWith(listArrangements: change(state.listArrangements));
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
  Future<void> setMetric() async => state = state.copyWith(
    depthUnit: DepthUnit.meters,
    temperatureUnit: TemperatureUnit.celsius,
    pressureUnit: PressureUnit.bar,
    volumeUnit: VolumeUnit.liters,
    weightUnit: WeightUnit.kilograms,
    altitudeUnit: AltitudeUnit.meters,
    distanceUnit: DistanceUnit.kilometers,
  );
  @override
  Future<void> setImperial() async => state = state.copyWith(
    depthUnit: DepthUnit.feet,
    temperatureUnit: TemperatureUnit.fahrenheit,
    pressureUnit: PressureUnit.psi,
    volumeUnit: VolumeUnit.cubicFeet,
    weightUnit: WeightUnit.pounds,
    altitudeUnit: AltitudeUnit.feet,
    distanceUnit: DistanceUnit.miles,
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
      if (current.length > 1) current.remove(days);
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
  Future<void> setDefaultShowPhotoMarkers(bool value) async =>
      state = state.copyWith(defaultShowPhotoMarkers: value);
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
  ) async {
    state = switch (sectionKey) {
      'dives' => state.copyWith(showDetailsPaneDives: value),
      'sites' => state.copyWith(showDetailsPaneSites: value),
      'buddies' => state.copyWith(showDetailsPaneBuddies: value),
      'trips' => state.copyWith(showDetailsPaneTrips: value),
      'equipment' => state.copyWith(showDetailsPaneEquipment: value),
      'diveCenters' => state.copyWith(showDetailsPaneDiveCenters: value),
      'certifications' => state.copyWith(showDetailsPaneCertifications: value),
      'courses' => state.copyWith(showDetailsPaneCourses: value),
      _ => state,
    };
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

/// Mock CurrentDiverIdNotifier that doesn't access the database
class MockCurrentDiverIdNotifier extends StateNotifier<String?>
    implements CurrentDiverIdNotifier {
  MockCurrentDiverIdNotifier() : super(null);

  @override
  Future<void> setCurrentDiver(String id) async => state = id;

  @override
  Future<void> clearCurrentDiver() async => state = null;
}

/// Standard test dive with bottomTime for widget testing
Dive createTestDiveWithBottomTime({
  String id = 'test-dive-1',
  int? diveNumber = 1,
  Duration? bottomTime = const Duration(minutes: 45),
  Duration? runtime = const Duration(minutes: 50),
  double? maxDepth = 25.0,
  double? avgDepth = 18.0,
  double? waterTemp = 22.0,
}) {
  return Dive(
    id: id,
    diveNumber: diveNumber,
    dateTime: DateTime(2026, 3, 28, 10, 0),
    entryTime: DateTime(2026, 3, 28, 10, 5),
    exitTime: DateTime(2026, 3, 28, 10, 50),
    bottomTime: bottomTime,
    runtime: runtime,
    maxDepth: maxDepth,
    avgDepth: avgDepth,
    waterTemp: waterTemp,
    tanks: const [],
    profile: const [],
    gear: looseGear(const []),
    notes: '',
    photoIds: const [],
    sightings: const [],
    weights: const [],
    tags: const [],
  );
}

/// Common provider overrides for widget tests
/// [linkedPreDiveSession] seeds the pre-dive checklist run the dive-detail
/// overflow menu sees. Parameterized rather than stacked as a second override
/// because Riverpod refuses to override the same family twice in one
/// container.
Future<List<Override>> getBaseOverrides({
  NearbyLinkManager? nearbyLinkManager,
  DemoPackage? demoPackage,
  MockSettingsNotifier? settingsNotifier,
  http.Client? weatherHttpClient,
  PreDiveSession? linkedPreDiveSession,
  Map<int, TripDayWeather>? tripDayWeather,
  List<TankPresetEntity>? tankPresets,
  NavTrack? primaryNavTrack,
  IncomingLinkSource? incomingLinks,
  NfcTagService? nfcTagService,
  List<Document> ownerDocuments = const [],
  List<Incident> incidents = const [],
  List<FeatureHealth>? dataHealth,
  DataFacts dataFacts = DataFacts.empty,
  DateTime? lastSync,
  List<String> syncPeerNames = const [],
  String? backupCloudAccountLabel,
  String? attachedStoreHint,
  bool? mediaStoreAttachedHere = false,
  List<String> accountLabels = const [],
  int accountsNeedingSignIn = 0,
  int sharedLibraryCount = 0,
  DateTime? sharedLibraryLastSync,
  LakePackManifest? lakePack,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  return [
    // No sample logbook is reachable unless a test says so: the real manifest
    // fetch would reach the network (demo mode, issue #3708).
    demoAvailabilityProvider.overrideWith((ref) async => demoPackage),
    // No lake is known unless a test passes its pack. Every native build
    // offers the lake map (issue #6183), and the real coverage reads files a
    // page would wait for, then fetches the published release.
    lakeCoverage(lakePack),
    sharedPreferencesProvider.overrideWithValue(prefs),
    settingsProvider.overrideWith(
      (ref) =>
          settingsNotifier ??
          // Pre-accepted by default: most widget tests have nothing to do
          // with the planning disclaimer (issue #3120), and its modal
          // dialog would otherwise pop up unasked and block taps on
          // whatever the test is actually exercising. A test for the
          // disclaimer itself passes its own [settingsNotifier].
          MockSettingsNotifier(
            const AppSettings(hasAcceptedPlanningDisclaimer: true),
          ),
    ),
    // Widget tests of the app root must never reach the app_links channel.
    incomingLinkSourceProvider.overrideWithValue(
      incomingLinks ?? const NoIncomingLinks(),
    ),
    // Widget tests never reach the NFC plugin.
    nfcTagServiceProvider.overrideWithValue(
      nfcTagService ?? const UnsupportedNfcTagService(),
    ),
    // Nor the Bluetooth radio the nearby link runs (issue #3731).
    nearbyLinkManagerProvider.overrideWithValue(
      nearbyLinkManager ?? FakeNearbyLinkManager(),
    ),
    // The app root starts the manifest subscription poller; a widget test
    // must not reach a feed, the keychain or the database through it.
    // Disposed with the scope like the real provider, so the warm-up timer
    // the app root starts never outlives the test's widget tree.
    subscriptionPollerSchedulerProvider.overrideWith((ref) {
      final scheduler = SubscriptionPollerScheduler.forTest(
        pollAllDue: (_) async => 0,
        activePollIntervals: () async => const [],
      );
      ref.onDispose(scheduler.dispose);
      return scheduler;
    }),
    currentDiverIdProvider.overrideWith((ref) => MockCurrentDiverIdNotifier()),
    // Settings > Data health (#3390, #3394) reads live sync, backup, library
    // and media state plus the database file; pages under test get a quiet,
    // not-set-up dashboard instead. A test of the dashboard overrides these.
    dataHealthProvider.overrideWithValue(
      dataHealth ??
          [
            for (final feature in DataFeature.values)
              FeatureHealth(
                feature: feature,
                level: HealthLevel.notSetUp,
                reason: HealthReason.notSetUp,
              ),
          ],
    ),
    dataFactsProvider.overrideWith((ref) async => dataFacts),
    lastSyncTimeProvider.overrideWithValue(lastSync),
    // The Data page row subtitles (#3482) read the sync account, the
    // attached store, the account roster and the joined libraries; stub
    // their leaf inputs so pages under test never reach a database.
    syncPeerNamesProvider.overrideWithValue(syncPeerNames),
    lastBackupCloudAccountLabelProvider.overrideWith(
      (ref) async => backupCloudAccountLabel,
    ),
    attachedStoreHintProvider.overrideWith((ref) async => attachedStoreHint),
    mediaStoreAttachedHereProvider.overrideWithValue(mediaStoreAttachedHere),
    accountLabelsProvider.overrideWith((ref) async => accountLabels),
    accountSignInsNeededProvider.overrideWithValue(accountsNeedingSignIn),
    libraryHealthSettledProvider.overrideWithValue(true),
    sharedLibrarySummaryProvider.overrideWithValue((
      count: sharedLibraryCount,
      lastSync: sharedLibraryLastSync,
    )),
    // The Dives app-bar data-quality badge watches a live Drift stream; stub
    // it with a static count so widget tests don't leave a pending timer.
    openQualityFindingsCountProvider.overrideWith((ref) => Stream.value(0)),
    // The dive-detail per-dive findings badge watches a live Drift stream too;
    // stub the family so DiveDetailPage-rendering tests don't strand its close
    // timer at teardown.
    diveOpenFindingsCountProvider.overrideWith(
      (ref, diveId) => Stream.value(0),
    ),
    // The dive-detail overflow menu asks whether a pre-dive checklist run is
    // attached (#1066); without this the family reaches the real repository
    // and a database that widget tests do not have.
    preDiveSessionForDiveProvider.overrideWith(
      (ref, diveId) async => linkedPreDiveSession,
    ),
    // spatialReckonedPathProvider checks for a linked underwater route
    // ahead of dead reckoning; without this it reaches the real repository
    // and a database widget tests do not have. Defaults to null (no linked
    // route, falling back to dead reckoning); pass primaryNavTrack to
    // exercise the nav-track branch.
    primaryNavTrackForDiveProvider.overrideWith(
      (ref, diveId) async => primaryNavTrack,
    ),
    // Every owner detail page shows a Documents section (issue #2613); it
    // reaches the real repository and a database widget tests do not have.
    documentsForOwnerProvider.overrideWith(
      (ref, owner) async => ownerDocuments,
    ),
    // The Diver Profile hub counts the active diver's near-miss log entries
    // (issue #3061); without this it reaches the real repository and a
    // database that widget tests do not have.
    incidentsProvider.overrideWith((ref) async => incidents),
    // Weather/elevation lookups must never hit the network in widget tests;
    // the default stub fails fast so altitude auto-fill resolves to null.
    weatherHttpClientProvider.overrideWithValue(
      weatherHttpClient ?? MockClient((_) async => http.Response('', 500)),
    ),
    // Stored trip day weather reaches the real repository and a database
    // widget tests do not have; the backfill would additionally walk the
    // story and fetch. Both default to inert here, so a test that cares about
    // the badge overrides tripDayWeatherProvider with its own rows.
    tripDayWeatherProvider.overrideWith(
      (ref, tripId) async => tripDayWeather ?? const {},
    ),
    tripDayWeatherBackfillProvider.overrideWith((ref, tripId) async {}),
    // The trimix mixer's cylinder dropdown reads the diver's global tank
    // presets (issue #1335 follow-up); without this it reaches the real
    // repository and a database widget tests do not have.
    tankPresetsProvider.overrideWith((ref) async => tankPresets ?? const []),
    // The dive Media card reads the Immich accounts; without this it
    // reaches a database widget tests do not have.
    immichAccountsProvider.overrideWith((ref) async => const []),
  ];
}
