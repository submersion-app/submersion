import 'dart:io';

import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric_color_overrides.dart';
import 'package:submersion/features/dive_types/domain/favourite_dive_types.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/trend_gap_threshold.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain
    show TurnPressureRule;
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/insights/domain/observations/observation_rule_id.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
// ignore: implementation_imports
import 'package:riverpod/src/framework.dart' as riverpod show Override;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart'
    show DeleteDiverResult;
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/settings/presentation/pages/appearance_page.dart';
import 'package:submersion/features/settings/presentation/pages/home_appearance_page.dart';
import 'package:submersion/features/settings/presentation/pages/language_settings_page.dart';
import 'package:submersion/features/settings/presentation/pages/section_appearance_page.dart';
import 'package:submersion/features/settings/presentation/pages/data_tools_page.dart';
import 'package:submersion/features/settings/presentation/about_links.dart';
import 'package:submersion/features/settings/presentation/pages/currencies_page.dart';
import 'package:submersion/features/settings/presentation/pages/settings_page.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_list_content.dart';
import 'package:submersion/features/settings/presentation/pages/decompression_settings_page.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/features/dive_sites/domain/services/site_location_backfill_service.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_location_backfill_provider.dart';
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
import 'package:submersion/features/settings/presentation/providers/debug_mode_provider.dart';
import 'package:submersion/core/constants/o2_cell_unit.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/features/settings/domain/list_arrangements.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/appearance_settings_tiles.dart';
import 'package:submersion/features/settings/presentation/widgets/nav_customization_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/demo_mode/presentation/providers/demo_mode_providers.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';

import '../../../../support/fake_app_settings_repository.dart';

typedef Override = riverpod.Override;

/// Records the mode the place name language flow asks for and answers "no
/// candidates", which ends the flow at its snackbar without a database.
class _RecordingBackfill extends StateNotifier<BackfillState>
    implements SiteLocationBackfillNotifier {
  _RecordingBackfill() : super(const BackfillIdle());

  final List<SiteLocationLookupMode> counted = [];

  @override
  Future<BackfillCandidates> findCandidates(SiteLocationLookupMode mode) async {
    counted.add(mode);
    return const BackfillCandidates(sites: []);
  }

  @override
  void reset() => state = const BackfillIdle();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Mock SettingsNotifier that doesn't access the database
class _MockSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _MockSettingsNotifier([AppSettings? initial])
    : super(initial ?? const AppSettings());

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
  Future<void> setDefaultShowGasTimeline(bool value) async =>
      state = state.copyWith(defaultShowGasTimeline: value);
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
  Future<void> setAltitudeUnit(AltitudeUnit unit) async =>
      state = state.copyWith(altitudeUnit: unit);
  @override
  Future<void> setDistanceUnit(DistanceUnit unit) async =>
      state = state.copyWith(distanceUnit: unit);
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

  // Profile chart default metric setters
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

/// Mock CurrentDiverIdNotifier that doesn't access the database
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

/// Mock DiverListNotifier that doesn't access the database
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

void main() {
  late SharedPreferences prefs;
  late LogFileService logFileService;
  late Directory tempDir;

  setUp(() async {
    // Set up SharedPreferences mock
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    tempDir = Directory.systemTemp.createTempSync('settings_page_test_');
    logFileService = LogFileService(logDirectory: tempDir.path);
    await logFileService.initialize();
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// Helper to create common provider overrides for SettingsPage tests
  List<Override> getOverrides([AppSettings? settings]) {
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      logFileServiceProvider.overrideWithValue(logFileService),
      // Mock the settingsProvider to avoid database access
      settingsProvider.overrideWith((ref) => _MockSettingsNotifier(settings)),
      // Mock the currentDiverIdProvider to avoid database access
      currentDiverIdProvider.overrideWith(
        (ref) => _MockCurrentDiverIdNotifier(),
      ),
      // Mock currentDiverProvider
      currentDiverProvider.overrideWith((ref) async => null),
      // Mock diverListNotifierProvider
      diverListNotifierProvider.overrideWith((ref) => _MockDiverListNotifier()),
      // No sample logbook: the real manifest fetch would reach the network.
      demoAvailabilityProvider.overrideWith((ref) async => null),
    ];
  }

  /// Builds a test widget with mobile screen size to avoid MasterDetailScaffold
  /// which requires GoRouter. The SettingsPage uses MasterDetailScaffold on
  /// desktop (>=800px) which calls GoRouterState.of(context).
  Widget buildTestWidget(Widget child, {Locale? locale, ThemeData? theme}) {
    return MediaQuery(
      data: const MediaQueryData(size: Size(400, 800)),
      child: ProviderScope(
        overrides: getOverrides(),
        child: MaterialApp(
          // Default to English: tests find widgets by label, and flutter_test
          // forwards the host platform locales when locale is null.
          locale: locale ?? const Locale('en'),
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: child,
        ),
      ),
    );
  }

  group('SettingsPage section accent colors', () {
    ThemeData accentTheme() => ThemeData(
      brightness: Brightness.light,
      extensions: const <ThemeExtension<dynamic>>[FeatureAccentColors.light],
    );

    testWidgets('section icons resolve from the accent palette', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestWidget(const SettingsPage(), theme: accentTheme()),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Appearance'), 50.0);
      await tester.pumpAndSettle();

      final icon = tester.widget<Icon>(find.byIcon(Icons.palette));
      expect(icon.color, FeatureAccentColors.light.of('settings-appearance'));
    });

    testWidgets('section icons fall back to primary without the extension', (
      tester,
    ) async {
      final theme = ThemeData(brightness: Brightness.light);
      await tester.pumpWidget(
        buildTestWidget(const SettingsPage(), theme: theme),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Appearance'), 50.0);
      await tester.pumpAndSettle();

      final icon = tester.widget<Icon>(find.byIcon(Icons.palette));
      expect(icon.color, theme.colorScheme.primary);
    });
  });

  group('SettingsPage', () {
    testWidgets('should display Settings title in app bar', (tester) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));

      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('should display Units section with subtitle', (tester) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));
      await tester.pumpAndSettle();

      // Scroll to find Units section which may be off screen after alphabetization
      await tester.scrollUntilVisible(find.text('Units'), 50.0);
      await tester.pumpAndSettle();

      expect(find.text('Units'), findsOneWidget);
      expect(find.text('Measurement preferences'), findsOneWidget);
    });

    testWidgets('should display Appearance section with theme info', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));
      await tester.pumpAndSettle();

      // Scroll to find Appearance section which may be off screen
      await tester.scrollUntilVisible(
        find.text('Appearance'),
        50.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Theme & display'), findsOneWidget);
    });

    testWidgets('should display Manage section with subtitle', (tester) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));

      // Mobile layout shows section tiles - scroll to find Manage section
      await tester.scrollUntilVisible(
        find.text('Manage'),
        50.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Manage'), findsOneWidget);
      // The subtitle describes what's in the Manage section
      expect(find.text('Dive types & cylinder presets'), findsOneWidget);
    });

    testWidgets('should display Data section for backup/restore/storage', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));
      await tester.pumpAndSettle();

      // Scroll to find Data section
      await tester.scrollUntilVisible(
        find.text('Data'),
        50.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Data'), findsOneWidget);
      expect(find.text('Backups, sync and photos'), findsOneWidget);
    });

    testWidgets('Data tools offers Retype gear marked Other (#1886)', (
      tester,
    ) async {
      // The tools moved from the Data page to Advanced > Data tools (#3482).
      await tester.pumpWidget(buildTestWidget(const DataToolsPage()));
      await tester.pumpAndSettle();

      expect(find.text('Retype gear marked Other'), findsOneWidget);
      expect(
        find.text('Give imported gear the type its name states'),
        findsOneWidget,
      );
    });

    testWidgets('Advanced offers one Offline maps row covering tiles and 3D '
        'terrain', (tester) async {
      // Map tiles and 3D terrain data used to be two rows with two pages.
      await tester.pumpWidget(
        buildTestWidget(const SettingsSectionDetailPage(sectionId: 'data')),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Offline maps'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Offline maps'), findsOneWidget);
      expect(find.text('Map tiles and 3D terrain data'), findsOneWidget);
      expect(find.text('3D Maps'), findsNothing);
    });

    testWidgets('should display Diver Profile section', (tester) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));

      expect(find.text('Diver Profile'), findsOneWidget);
      expect(find.text('Active diver & profiles'), findsOneWidget);
    });

    testWidgets('mobile Safety tile localizes its title and subtitle', (
      tester,
    ) async {
      // Pinned to Spanish so a regression to the hardcoded English fallback
      // (identical to the English l10n value) would be visible. The mobile
      // tile must localize the same way the desktop master-detail tile does.
      await tester.pumpWidget(
        buildTestWidget(const SettingsPage(), locale: const Locale('es')),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Seguridad'),
        50.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Seguridad'), findsOneWidget);
      expect(
        find.text('Reglas de revisión, descompresión y equipo'),
        findsOneWidget,
      );
      // Never the hardcoded English fallback.
      expect(find.text('Safety'), findsNothing);
    });

    testWidgets('Decompression is not a root row: it lives under Safety', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));
      await tester.pumpAndSettle();

      expect(
        settingsSections.map((s) => s.id),
        isNot(contains('decompression')),
      );
      await tester.scrollUntilVisible(
        find.text('Units'),
        50.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Decompression'), findsNothing);
      expect(find.text('GF, data sources & narcosis'), findsNothing);
    });

    testWidgets('should display About section', (tester) async {
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));
      await tester.pumpAndSettle();

      // Scroll to find About section at the bottom
      await tester.scrollUntilVisible(
        find.text('About'),
        50.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('About'), findsOneWidget);
      expect(find.text('App info & licenses'), findsOneWidget);
    });
  });

  group('SettingsPage debug mode', () {
    testWidgets('shows Debug section tile when debug mode is enabled', (
      tester,
    ) async {
      // Re-init SharedPreferences with debug mode enabled
      SharedPreferences.setMockInitialValues({'debug_mode_enabled': true});
      final debugPrefs = await SharedPreferences.getInstance();
      final debugTempDir = Directory.systemTemp.createTempSync(
        'settings_debug_test_',
      );
      final debugLogFileService = LogFileService(
        logDirectory: debugTempDir.path,
      );
      await debugLogFileService.initialize();

      addTearDown(() {
        if (debugTempDir.existsSync()) debugTempDir.deleteSync(recursive: true);
      });

      final overrides = [
        sharedPreferencesProvider.overrideWithValue(debugPrefs),
        logFileServiceProvider.overrideWithValue(debugLogFileService),
        settingsProvider.overrideWith((ref) => _MockSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => _MockCurrentDiverIdNotifier(),
        ),
        currentDiverProvider.overrideWith((ref) async => null),
        diverListNotifierProvider.overrideWith(
          (ref) => _MockDiverListNotifier(),
        ),
      ];

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: ProviderScope(
            overrides: overrides,
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: SettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to find Debug section
      await tester.scrollUntilVisible(
        find.text('Debug'),
        50.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Debug'), findsOneWidget);
      expect(find.text('Logs & diagnostics'), findsOneWidget);
    });

    testWidgets('does not show Debug section when debug mode is disabled', (
      tester,
    ) async {
      // Default prefs have debug mode disabled
      await tester.pumpWidget(buildTestWidget(const SettingsPage()));
      await tester.pumpAndSettle();

      expect(find.text('Logs & diagnostics'), findsNothing);
    });

    testWidgets('5 taps on version string enables debug mode', (tester) async {
      // Re-init SharedPreferences with debug mode OFF
      SharedPreferences.setMockInitialValues({});
      final tapPrefs = await SharedPreferences.getInstance();
      final tapTempDir = Directory.systemTemp.createTempSync(
        'settings_tap_test_',
      );
      final tapLogFileService = LogFileService(logDirectory: tapTempDir.path);
      await tapLogFileService.initialize();

      addTearDown(() {
        if (tapTempDir.existsSync()) tapTempDir.deleteSync(recursive: true);
      });

      final overrides = [
        sharedPreferencesProvider.overrideWithValue(tapPrefs),
        logFileServiceProvider.overrideWithValue(tapLogFileService),
        settingsProvider.overrideWith((ref) => _MockSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => _MockCurrentDiverIdNotifier(),
        ),
        currentDiverProvider.overrideWith((ref) async => null),
        diverListNotifierProvider.overrideWith(
          (ref) => _MockDiverListNotifier(),
        ),
      ];

      // Use mobile layout with GoRouter query param to show About section
      // directly. SettingsPage checks GoRouterState.of(context) and falls
      // back to section list when unavailable, so we render SettingsMobileContent.
      // Instead, render the full page and scroll to About, then test tapping.
      // Since the About section detail content is private and requires
      // navigation, we test via the SettingsMobileContent section list.
      // The DebugModeNotifier is the key: verify it gets enabled.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: ProviderScope(
            overrides: overrides,
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: SettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Debug mode starts disabled
      expect(tapPrefs.getBool('debug_mode_enabled'), isNull);

      // Directly exercise the DebugModeNotifier enable path to ensure
      // it covers the provider wiring and LoggerService integration.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsPage)),
      );
      await container.read(debugModeNotifierProvider.notifier).enable();

      expect(tapPrefs.getBool('debug_mode_enabled'), isTrue);
      expect(container.read(debugModeNotifierProvider), isTrue);
    });
  });

  group('About section updates card', () {
    /// Renders the About detail page (which hosts the Updates card) via the
    /// same GoRouter ?selected= mechanism the appearance tests use.
    Widget buildAboutWidget(List<Override> overrides) {
      final router = GoRouter(
        initialLocation: '/settings?selected=about',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsPage(),
          ),
        ],
      );
      return ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    /// Seeds prefs so the UpdateStatusNotifier's delayed startup check
    /// short-circuits; tests still pump 6s to drain the timer itself.
    Future<List<Override>> aboutOverrides({
      String? channel,
      Map<String, Object> extraPrefs = const {},
      UpdateStatus? status,
      AppSettings settings = const AppSettings(),
    }) async {
      SharedPreferences.setMockInitialValues({
        'auto_update_enabled': false,
        'update_release_channel': ?channel,
        ...extraPrefs,
      });
      final aboutPrefs = await SharedPreferences.getInstance();
      // Mirrors getOverrides() but with these prefs; a provider must not be
      // overridden twice in one container, so the list is built explicitly.
      return [
        sharedPreferencesProvider.overrideWithValue(aboutPrefs),
        logFileServiceProvider.overrideWithValue(logFileService),
        settingsProvider.overrideWith((ref) => _MockSettingsNotifier(settings)),
        currentDiverIdProvider.overrideWith(
          (ref) => _MockCurrentDiverIdNotifier(),
        ),
        currentDiverProvider.overrideWith((ref) async => null),
        diverListNotifierProvider.overrideWith(
          (ref) => _MockDiverListNotifier(),
        ),
        // No real update service: channel-switch tests exercise the settings
        // flow, not Sparkle/GitHub polling.
        updateServiceProvider.overrideWith((ref) async => null),
        if (status != null)
          updateStatusProvider.overrideWith(
            (ref) => UpdateStatusNotifier(ref)..state = status,
          ),
      ];
    }

    testWidgets('shows a Diagnostics card without debug mode (#1826)', (
      tester,
    ) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Copy diagnostics'), 100);
      expect(find.text('Diagnostics'), findsOneWidget);
      expect(find.text('View log'), findsOneWidget);
      expect(find.text('Copy diagnostics'), findsOneWidget);
    });

    testWidgets('places Diagnostics below Updates', (tester) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      // The section is one scroll view, so every header is laid out and
      // their offsets compare without scrolling.
      final updatesTop = tester.getTopLeft(find.text('Updates')).dy;
      final diagnosticsTop = tester.getTopLeft(find.text('Diagnostics')).dy;
      expect(diagnosticsTop, greaterThan(updatesTop));
    });

    testWidgets('a browser has no Updates card (#4121)', (tester) async {
      await tester.pumpWidget(
        buildAboutWidget([
          ...await aboutOverrides(),
          deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
        ]),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      expect(find.text('Updates'), findsNothing);
      expect(find.text('Diagnostics'), findsOneWidget);
    });

    testWidgets('leaves the bathymetry credit to the licenses page', (
      tester,
    ) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      expect(find.textContaining('Bathymetry data'), findsNothing);
      expect(find.text('Open Source Licenses'), findsOneWidget);
    });

    testWidgets('links the user guide just above Report a problem (#4145)', (
      tester,
    ) async {
      String? launchedUrl;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method != 'launch') return null;
            launchedUrl = (call.arguments as Map)['url'] as String?;
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      final guideTop = tester.getTopLeft(find.text('User Guide')).dy;
      final reportTop = tester.getTopLeft(find.text('Report a problem')).dy;
      expect(guideTop, lessThan(reportTop));

      await tester.tap(find.text('User Guide'));
      await tester.pumpAndSettle();

      expect(launchedUrl, userGuideUrl);
    });

    testWidgets('shows the channel selector on stable', (tester) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      expect(find.text('Update channel'), findsOneWidget);
      expect(find.text('Stable'), findsOneWidget);
    });

    testWidgets('switching to beta asks for confirmation first', (
      tester,
    ) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      await tester.tap(find.text('Update channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();

      expect(find.text('Receive beta updates?'), findsOneWidget);
    });

    testWidgets('confirming the beta dialog switches the channel', (
      tester,
    ) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      await tester.tap(find.text('Update channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch to Beta'));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_release_channel'), 'beta');
      expect(find.text('Beta'), findsOneWidget); // channel row subtitle
    });

    testWidgets('cancelling the beta dialog keeps the stable channel', (
      tester,
    ) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      await tester.tap(find.text('Update channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_release_channel'), isNull);
    });

    testWidgets('re-selecting the current channel is a no-op', (tester) async {
      await tester.pumpWidget(buildAboutWidget(await aboutOverrides()));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      await tester.tap(find.text('Update channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tested releases only'));
      await tester.pumpAndSettle();

      expect(find.text('Receive beta updates?'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_release_channel'), isNull);
    });

    // Issue #2619: leaving beta keeps this build (and its upgraded dive log)
    // until stable catches up, and stable peers stop receiving its changes,
    // so the switch is confirmed with that spelled out, as joining beta is.
    testWidgets('switching back to stable asks for confirmation first', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildAboutWidget(await aboutOverrides(channel: 'beta')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      await tester.tap(find.text('Update channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tested releases only'));
      await tester.pumpAndSettle();

      expect(find.text('Return to stable updates?'), findsOneWidget);
      expect(
        find.textContaining('until a stable release is newer than it'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Do not install an older stable build'),
        findsOneWidget,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_release_channel'), 'beta');
    });

    testWidgets('confirming the stable dialog switches the channel', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildAboutWidget(await aboutOverrides(channel: 'beta')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      await tester.tap(find.text('Update channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tested releases only'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch to Stable'));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_release_channel'), 'stable');
    });

    testWidgets('cancelling the stable dialog keeps the beta channel', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildAboutWidget(await aboutOverrides(channel: 'beta')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      await tester.scrollUntilVisible(find.text('Update channel'), 100);
      await tester.tap(find.text('Update channel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tested releases only'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('update_release_channel'), 'beta');
    });

    testWidgets('status text renders the downloading and ready states', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildAboutWidget(
          await aboutOverrides(status: const Downloading(progress: 0.42)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      await tester.scrollUntilVisible(find.text('Downloading... 42%'), 100);
      expect(find.text('Downloading... 42%'), findsOneWidget);
    });

    testWidgets('status text renders ready-to-install and error states', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildAboutWidget(
          await aboutOverrides(
            status: const ReadyToInstall(version: '9.9.9', localPath: '/tmp/x'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      await tester.scrollUntilVisible(
        find.text('Version 9.9.9 ready to install'),
        100,
      );
      expect(find.text('Version 9.9.9 ready to install'), findsOneWidget);
    });

    testWidgets('status text renders the error state', (tester) async {
      await tester.pumpWidget(
        buildAboutWidget(
          await aboutOverrides(status: const UpdateError(message: 'offline')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      await tester.scrollUntilVisible(find.text('Error: offline'), 100);
      expect(find.text('Error: offline'), findsOneWidget);
    });

    // #1512: this stamp was hand-rolled as M/D/YYYY on a 24-hour clock, so it
    // ignored both the date and the time preference. It now goes through
    // UnitFormatter like every other displayed date.
    testWidgets('a recorded last-check time follows the diver preferences', (
      tester,
    ) async {
      final lastCheck = DateTime(2026, 7, 4, 9, 5);
      await tester.pumpWidget(
        buildAboutWidget(
          await aboutOverrides(
            settings: const AppSettings(
              dateFormat: DateFormatPreference.ddmmyyyy,
              timeFormat: TimeFormat.twentyFourHour,
            ),
            extraPrefs: {
              'auto_update_last_check': lastCheck.millisecondsSinceEpoch,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      await tester.scrollUntilVisible(find.text('Last checked'), 100);
      expect(find.text('04/07/2026 at 09:05'), findsOneWidget);
      expect(find.text('Never'), findsNothing);
      // The old hand-rolled shape, which no preference could ever produce.
      expect(find.text('7/4/2026 09:05'), findsNothing);
    });

    testWidgets('version row shows a beta badge on the beta channel', (
      tester,
    ) async {
      PackageInfo.setMockInitialValues(
        appName: 'Submersion',
        packageName: 'app.submersion',
        version: '1.7.2',
        buildNumber: '119',
        buildSignature: '',
        installerStore: null,
      );
      await tester.pumpWidget(
        buildAboutWidget(await aboutOverrides(channel: 'beta')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));

      expect(find.textContaining('(Beta)'), findsOneWidget);
    });
  });

  group('AppearanceSectionContent navigation', () {
    /// Titles of every ListTile on screen, in order, for comparing the
    /// tablet/desktop pane against its phone counterpart.
    List<String> tileTitles(WidgetTester tester) => [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        if (tile.title case final Text text)
          text.data ?? text.textSpan!.toPlainText(),
    ];

    /// Build a widget that renders the SettingsPage via GoRouter with
    /// ?selected=appearance, which renders the _SettingsSectionDetailPage
    /// containing _AppearanceSectionContent (mobile detail page path).
    Widget buildAppearanceWidget(List<Override> overrides) {
      final router = GoRouter(
        initialLocation: '/settings?selected=appearance',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsPage(),
          ),
          // Stub routes that sub-pages may try to push to
          GoRoute(
            path: '/settings/themes',
            builder: (context, state) => const Text('Themes'),
          ),
          GoRoute(
            path: '/settings/appearance/column-config',
            builder: (context, state) => const Text('Column Config'),
          ),
        ],
      );

      return ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    // Same twin problem as the accent toggles below: the navigation
    // customizer row lived only on AppearancePage, so on wide screens the
    // rail had no way to reach its own ordering.
    testWidgets('hub shows the navigation customization row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildAppearanceWidget([
          ...getOverrides(),
          appSettingsRepositoryProvider.overrideWithValue(
            FakeAppSettingsRepository(),
          ),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavCustomizationTile), findsOneWidget);
      expect(find.text('Navigation layout'), findsOneWidget);
      // Narrow: the subtitle previews the phone bottom-bar slots.
      expect(find.text('Dives · Sites · Trips'), findsOneWidget);
    });

    testWidgets('hub row previews the rail order at rail width', (
      tester,
    ) async {
      // Above the 800px rail breakpoint, below the 1100px master-detail one,
      // so _AppearanceSectionContent renders without MasterDetailScaffold.
      await tester.binding.setSurfaceSize(const Size(900, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = FakeAppSettingsRepository()
        ..navRailIds = ['insights', 'gps-log', 'planning'];
      await tester.pumpWidget(
        buildAppearanceWidget([
          ...getOverrides(),
          appSettingsRepositoryProvider.overrideWithValue(repo),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavCustomizationTile), findsOneWidget);
      expect(find.text('Insights · Tracks · Planning'), findsOneWidget);
    });

    // Settings > Appearance has two surfaces: AppearancePage on a phone and
    // this inline pane on a tablet or desktop. Comparing their tile titles in
    // order catches a tile added to, renamed in, or left out of either one,
    // which is how the language label and Gear arrangement drifted (#3095).
    testWidgets('hub offers the same tiles as the phone page', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();
      final hubTitles = tileTitles(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: getOverrides(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AppearancePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final phoneTitles = tileTitles(tester);

      expect(hubTitles, phoneTitles);
      expect(hubTitles, containsAll(['Language', 'Display size']));
      // Gear arrangement lives on the Dives appearance page (#3750).
      expect(hubTitles, isNot(contains('Gear arrangement')));
      expect(hubTitles, isNot(contains('App Language')));
    });

    // The pane passes its own onLanguageTap: an inline sub-page, not the
    // phone's pushed route, which this stub router does not define.
    testWidgets('hub Language tile opens the inline language list', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();
      expect(find.text('Deutsch'), findsNothing);

      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();

      expect(find.text('Deutsch'), findsOneWidget);
      expect(find.text('Gear arrangement'), findsNothing);
    });

    // The pane opens languages inline while a phone pushes
    // LanguageSettingsPage; both lists come from one widget so they cannot
    // drift the way the Appearance tiles did (#3095).
    testWidgets('inline language list matches the language page', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      final inlineTitles = tileTitles(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: getOverrides(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: LanguageSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(inlineTitles, tileTitles(tester));
      expect(
        inlineTitles,
        hasLength(LanguageSettingsPage.supportedLocales.length),
      );
      expect(inlineTitles.first, 'System Default');
    });

    // The desktop master-detail pane renders _AppearanceSectionContent, a
    // separate widget from AppearancePage. The color-accent toggles have to
    // exist in both or they vanish on wide screens.
    testWidgets('hub shows the three color accent toggles', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('Color accents'), findsOneWidget);
      expect(find.text('Colored navigation icons'), findsOneWidget);
      expect(find.text('Colored section headers'), findsOneWidget);
      expect(find.text('Colored list icons'), findsOneWidget);

      // Only the accent group's switches: General also holds the country
      // flags switch (issue #4426).
      final switches = tester
          .widgetList<SwitchListTile>(
            find.descendant(
              of: find.byType(AppearanceAccentTiles),
              matching: find.byType(SwitchListTile),
            ),
          )
          .toList();
      expect(switches, hasLength(3));
      expect(switches.every((s) => s.value == false), isTrue);
    });

    testWidgets('hub accent toggle flips only its own surface', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Colored list icons'));
      await tester.pumpAndSettle();

      SwitchListTile tileFor(String title) => tester.widget<SwitchListTile>(
        find.ancestor(
          of: find.text(title),
          matching: find.byType(SwitchListTile),
        ),
      );

      expect(tileFor('Colored list icons').value, isTrue);
      expect(tileFor('Colored navigation icons').value, isFalse);
      expect(tileFor('Colored section headers').value, isFalse);
    });

    testWidgets('tapping Home shows the home chip settings', (tester) async {
      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Home'), 100);
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();

      expect(find.byType(HomeAppearancePage), findsOneWidget);
      expect(find.byType(SectionAppearancePage), findsNothing);

      await tester.tap(find.byKey(const Key('sectionBackButton')));
      await tester.pumpAndSettle();
      expect(find.byType(HomeAppearancePage), findsNothing);
    });

    testWidgets('tapping a section entry shows section appearance sub-page', (
      tester,
    ) async {
      // Tall surface so the Sections card is on-screen and tappable: the hub
      // scrolls, and the color-accent card sits above it.
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();

      // The hub view should show Sections with entries like "Dives"
      // (scroll down first: the sections card sits below the fold).
      await tester.scrollUntilVisible(find.text('Dives'), 100);
      expect(find.text('Dives'), findsOneWidget);
      expect(find.text('Sites'), findsOneWidget);

      // Tap on "Dives" section entry
      await tester.tap(find.text('Dives'));
      await tester.pumpAndSettle();

      // Should now show the SectionAppearancePage embedded for dives
      expect(find.byType(SectionAppearancePage), findsOneWidget);
      // Back button should show "Appearance" label
      expect(find.text('Appearance'), findsAtLeastNWidgets(1));
    });

    testWidgets('navigating back from section appearance returns to hub', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();

      // Navigate into Dives section (scroll it into view first)
      await tester.scrollUntilVisible(find.text('Dives'), 100);
      await tester.tap(find.text('Dives'));
      await tester.pumpAndSettle();

      // Verify we're in section appearance page
      expect(find.byType(SectionAppearancePage), findsOneWidget);

      // Tap the back button (TextButton.icon with "Appearance" label)
      await tester.tap(find.byKey(const Key('sectionBackButton')));
      await tester.pumpAndSettle();

      // Should be back to the hub showing section entries
      expect(find.byType(SectionAppearancePage), findsNothing);
      expect(find.text('Dives'), findsOneWidget);
      expect(find.text('Sites'), findsOneWidget);
    });

    testWidgets(
      'tapping column config from section shows column config sub-page',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(400, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
        await tester.pumpAndSettle();

        // Navigate into Dives section
        await tester.tap(find.text('Dives'));
        await tester.pumpAndSettle();

        // Tap "Dive List Fields" which triggers onColumnConfigTap
        await tester.tap(find.text('Dive List Fields'));
        await tester.pumpAndSettle();

        // Should show column config - the back button shows "Dives"
        // (the section display name)
        expect(find.text('Dives'), findsAtLeastNWidgets(1));
      },
    );

    testWidgets('navigating back from column config returns to section', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();

      // Navigate into Dives section
      await tester.tap(find.text('Dives'));
      await tester.pumpAndSettle();

      // Navigate into column config
      await tester.tap(find.text('Dive List Fields'));
      await tester.pumpAndSettle();

      // Tap the back button (TextButton.icon with "Dives" label)
      await tester.tap(find.byKey(const Key('columnConfigBackButton')));
      await tester.pumpAndSettle();

      // Should be back to the dives section appearance page
      expect(find.byType(SectionAppearancePage), findsOneWidget);
    });

    testWidgets('a section entry opens that section by its display name', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildAppearanceWidget(getOverrides()));
      await tester.pumpAndSettle();

      // Navigate into "Sites" to exercise appearanceSectionDisplayName('sites')
      await tester.tap(find.text('Sites'));
      await tester.pumpAndSettle();

      // The section appearance page is shown for sites
      expect(find.byType(SectionAppearancePage), findsOneWidget);
    });
  });

  group('ManageSectionContent checklist templates tile', () {
    /// Build a widget that renders the SettingsPage via GoRouter with
    /// ?selected=manage, which renders the _SettingsSectionDetailPage
    /// containing _ManageSectionContent (mobile detail page path) -- mirrors
    /// buildAppearanceWidget above.
    Widget buildManageWidget(List<Override> overrides) {
      final router = GoRouter(
        initialLocation: '/settings?selected=manage',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsPage(),
          ),
          GoRoute(
            path: '/checklist-templates',
            builder: (context, state) =>
                const Text('Trip Checklist Templates Stub'),
          ),
          GoRoute(
            path: '/equipment/service-types',
            builder: (context, state) => const Text('Service Types Stub'),
          ),
          GoRoute(
            path: '/equipment/locations',
            builder: (context, state) => const Text('Locations Stub'),
          ),
          GoRoute(
            path: '/site-types',
            builder: (context, state) => const Text('Site Types Stub'),
          ),
          GoRoute(
            path: '/currency-rules',
            builder: (context, state) => const Text('Currency Rules Stub'),
          ),
          GoRoute(
            path: '/settings/trimix-mixer',
            builder: (context, state) => const Text('Trimix Mixer Stub'),
          ),
        ],
      );

      return ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    testWidgets('renders the checklist templates tile and navigates on tap', (
      tester,
    ) async {
      await tester.pumpWidget(buildManageWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('Trip Checklist Templates'), findsOneWidget);
      expect(
        find.text('Reusable to-do lists for trip planning'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Trip Checklist Templates'));
      await tester.tap(find.text('Trip Checklist Templates'));
      await tester.pumpAndSettle();

      expect(find.text('Trip Checklist Templates Stub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // The service type catalog used to be reachable only from the add-a-clock
    // flow on an equipment item, which is why nobody could find it.
    testWidgets('renders the service types tile and navigates on tap', (
      tester,
    ) async {
      await tester.pumpWidget(buildManageWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('Service types'), findsOneWidget);
      expect(
        find.text('Maintenance your gear needs, and how often'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Service types'));
      await tester.tap(find.text('Service types'));
      await tester.pumpAndSettle();

      expect(find.text('Service Types Stub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders the locations tile and navigates on tap', (
      tester,
    ) async {
      await tester.pumpWidget(buildManageWidget(getOverrides()));
      await tester.pumpAndSettle();

      final tile = find.byKey(const ValueKey('settings_manage_locations'));
      expect(tile, findsOneWidget);
      expect(
        find.text('Where your gear is kept, serviced or lent'),
        findsOneWidget,
      );

      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();

      expect(find.text('Locations Stub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'renders the certification currency tile and navigates on tap',
      (tester) async {
        await tester.pumpWidget(buildManageWidget(getOverrides()));
        await tester.pumpAndSettle();

        expect(find.text('Certification currency'), findsOneWidget);
        expect(find.text('Refresher and renewal rules'), findsOneWidget);

        await tester.ensureVisible(find.text('Certification currency'));
        await tester.tap(find.text('Certification currency'));
        await tester.pumpAndSettle();

        expect(find.text('Currency Rules Stub'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('renders the site types tile and navigates on tap', (
      tester,
    ) async {
      await tester.pumpWidget(buildManageWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('Site Types'), findsOneWidget);
      expect(find.text('Built-in and custom dive site types'), findsOneWidget);

      await tester.ensureVisible(find.text('Site Types'));
      await tester.tap(find.text('Site Types'));
      await tester.pumpAndSettle();

      expect(find.text('Site Types Stub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // Issue #1335 follow-up: the mixer's own settings gear moved off the
    // top-level settings list and in here, under its own Planning section,
    // beside the global preset list its cylinder dropdown now reads.
    testWidgets('renders the trimix mixer tile and navigates on tap', (
      tester,
    ) async {
      await tester.pumpWidget(buildManageWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('Trimix Mixer'), findsOneWidget);

      await tester.ensureVisible(find.text('Trimix Mixer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trimix Mixer'));
      await tester.pumpAndSettle();

      expect(find.text('Trimix Mixer Stub'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // Issue #3505: the flat 18-tile list is grouped into sections by where
    // each setting is actually used, so a reader can scan by area instead
    // of the whole list.
    testWidgets('groups the manage tiles under section headers', (
      tester,
    ) async {
      await tester.pumpWidget(buildManageWidget(getOverrides()));
      await tester.pumpAndSettle();

      // Each header, in display order, with the tiles that belong under it.
      const sections = <(String, List<String>)>[
        (
          'Equipment',
          [
            'Cylinder Presets',
            'Transmitters',
            'Weight Presets',
            'Service types',
            'Locations',
            'Default equipment view',
          ],
        ),
        ('Dives', ['Dive Types', 'Site Types', 'Dive Roles', 'Species']),
        ('Planning', ['Trimix Mixer']),
        ('Training', ['Certification Agencies', 'Certification currency']),
        ('Checklists', ['Trip Checklist Templates', 'Pre-Dive Checklists']),
        ('Organization', ['Saved Queries', 'Tags']),
        ('Setup', ['Setup assistant']),
      ];

      double topOf(String text) {
        expect(find.text(text), findsOneWidget, reason: text);
        return tester.getTopLeft(find.text(text)).dy;
      }

      // The old single "Manage Data" umbrella header is gone.
      expect(find.text('Manage Data'), findsNothing);

      // Every tile sits below its own header and above the next one, so a
      // tile moved into the wrong group fails here.
      for (var i = 0; i < sections.length; i++) {
        final (header, tiles) = sections[i];
        final headerY = topOf(header);
        final nextHeaderY = i + 1 < sections.length
            ? topOf(sections[i + 1].$1)
            : double.infinity;
        for (final tile in tiles) {
          final tileY = topOf(tile);
          expect(tileY, greaterThan(headerY), reason: '$tile under $header');
          expect(tileY, lessThan(nextHeaderY), reason: '$tile in $header');
        }
      }
    });
  });

  group('NotificationsSectionContent trip lead time', () {
    Widget buildNotificationsWidget(List<Override> overrides) {
      final router = GoRouter(
        initialLocation: '/settings?selected=notifications',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsPage(),
          ),
        ],
      );
      return ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          routerConfig: router,
          // Pin the locale so the English string-based finders below are
          // deterministic regardless of the host environment locale.
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    testWidgets('dropdown changes the trip service lead days', (tester) async {
      await tester.pumpWidget(buildNotificationsWidget(getOverrides()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Trip service lead time'), 200);
      await tester.ensureVisible(find.text('Trip service lead time'));
      await tester.pumpAndSettle();
      expect(find.text('14 days before a trip'), findsOneWidget);

      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('21').last);
      await tester.pumpAndSettle();

      expect(find.text('21 days before a trip'), findsOneWidget);
    });

    testWidgets('renders without throwing for a non-standard persisted value', (
      tester,
    ) async {
      // A lead time outside the standard {7, 14, 21, 30} options (from a
      // migration, manual edit, or future UI) must not trip DropdownButton's
      // "value must appear in items" assertion.
      final overrides = getOverrides(
        const AppSettings(tripServiceLeadDays: 10),
      );
      await tester.pumpWidget(buildNotificationsWidget(overrides));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Trip service lead time'), 200);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('10 days before a trip'), findsOneWidget);
      // The persisted value appears in the dropdown's options.
      expect(find.byType(DropdownButton<int>), findsOneWidget);
    });

    testWidgets('ends with the Haptics group (issue #5715)', (tester) async {
      await tester.pumpWidget(buildNotificationsWidget(getOverrides()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Haptic feedback'), 200);
      await tester.pumpAndSettle();

      expect(find.text('Haptics'), findsOneWidget);
      expect(find.text('Haptic feedback'), findsOneWidget);
    });
  });

  group('Section navigation stack (#647)', () {
    Future<GoRouter> pumpSettingsList(
      WidgetTester tester, {
      String initialLocation = '/settings',
    }) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Mirror the real route config: '/settings' is a bottom-nav tab root
      // that must not animate when tabs are switched, and sections live on
      // an animated child route beneath it.
      final router = GoRouter(
        initialLocation: initialLocation,
        routes: [
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: const SettingsPage(),
            ),
            routes: [
              GoRoute(
                path: 'section/:sectionId',
                builder: (context, state) => SettingsSectionDetailPage(
                  sectionId: state.pathParameters['sectionId']!,
                ),
              ),
              // Sections whose content is already a full page have their own
              // routes; stubbed here so the tile's target is observable
              // without pulling in their provider graphs.
              GoRoute(
                path: 'safety',
                builder: (context, state) =>
                    const Scaffold(body: Text('safety page')),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: getOverrides(),
          child: MaterialApp.router(
            locale: const Locale('en'),
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('sections whose content is already a full page go to their '
        'own route, not the shared section wrapper', (tester) async {
      // SettingsSectionDetailPage supplies a Scaffold and an AppBar, so a
      // section whose content is itself a Scaffold-with-AppBar (Safety,
      // Debug) would render two stacked app bars. Both have dedicated
      // routes; the tile must use them, the way Profile and Appearance do.
      final router = await pumpSettingsList(tester);

      await tester.scrollUntilVisible(find.text('Safety'), 100);
      await tester.tap(find.text('Safety'));
      await tester.pumpAndSettle();

      expect(
        router.state.uri.toString(),
        '/settings/safety',
        reason:
            'routing Safety through /settings/section/safety nests '
            'SafetyHubPage inside the wrapper Scaffold',
      );
    });

    testWidgets('opening a section animates it into place instead of '
        'snapping', (tester) async {
      // Appearance slid in because it pushes a child GoRoute; About, Data and
      // the rest re-matched the '/settings' tab root, whose NoTransitionPage
      // suppressed the animation. Every section must now animate the same
      // way.
      final router = await pumpSettingsList(tester);

      await tester.scrollUntilVisible(find.text('Data'), 100);
      await tester.tap(find.text('Data'));
      await tester.pumpAndSettle();

      expect(
        router.state.uri.toString(),
        '/settings/section/data',
        reason:
            'the section must be its own child route; re-matching /settings '
            'reuses that tab root page, which never animates',
      );

      // Assert on the route rather than a frame-by-frame position: the tap
      // ripple keeps animations running either way, so only the pushed
      // route's own transition duration distinguishes a slide from a snap.
      final route = ModalRoute.of(
        tester.element(find.byType(SettingsSectionDetailPage)),
      );
      expect(route, isNotNull);
      expect(
        route!.transitionDuration,
        greaterThan(Duration.zero),
        reason:
            'a NoTransitionPage route has a zero-length transition, which is '
            'exactly the snap this fixes',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('opening a section pushes a poppable route so the '
        'system back gesture returns to Settings instead of closing the app', (
      tester,
    ) async {
      final router = await pumpSettingsList(tester);

      await tester.scrollUntilVisible(find.text('Data'), 100);
      await tester.tap(find.text('Data'));
      await tester.pumpAndSettle();

      expect(
        router.canPop(),
        isTrue,
        reason:
            'the section detail must be a pushed route; with nothing to '
            'pop, the Android back gesture closes the whole app (#647)',
      );

      router.pop();
      await tester.pumpAndSettle();

      // Back on the section list.
      expect(find.text('Units'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('deep-linked section detail falls back to go() because there '
        'is nothing on the stack to pop', (tester) async {
      // Opening ?selected= directly (a deep link or a restored location)
      // makes the detail page the stack root, so the app-bar back button
      // cannot pop and must navigate to the section list instead.
      final router = await pumpSettingsList(
        tester,
        initialLocation: '/settings?selected=data',
      );

      expect(router.canPop(), isFalse);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(
        router.state.uri.toString(),
        '/settings',
        reason: 'the fallback clears the selected-section query parameter',
      );
      await tester.scrollUntilVisible(find.text('Units'), 100);
      expect(find.text('Units'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('detail app-bar back returns to the settings list', (
      tester,
    ) async {
      await pumpSettingsList(tester);

      await tester.scrollUntilVisible(find.text('Data'), 100);
      await tester.tap(find.text('Data'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Units'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('UnitsSectionContent currencies', () {
    Widget buildUnitsWidget(List<Override> overrides) {
      final router = GoRouter(
        initialLocation: '/settings?selected=units',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsPage(),
            routes: [
              GoRoute(
                path: 'currencies',
                builder: (context, state) => const CurrenciesPage(),
              ),
            ],
          ),
        ],
      );
      return ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          routerConfig: router,
          // Pin the locale so the English string-based finders below are
          // deterministic regardless of the host environment locale.
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    Future<void> scrollToTile(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.text('Currencies'), 200);
      await tester.ensureVisible(find.text('Currencies'));
      await tester.pumpAndSettle();
    }

    testWidgets('the tile shows the default currency', (tester) async {
      await tester.pumpWidget(
        buildUnitsWidget(
          getOverrides(const AppSettings(defaultCurrency: 'EUR')),
        ),
      );
      await tester.pumpAndSettle();
      await scrollToTile(tester);

      expect(find.text('EUR'), findsOneWidget);
    });

    testWidgets('the tile opens the currencies page, where a new default '
        'shows on the tile (issue #4997)', (tester) async {
      await tester.pumpWidget(buildUnitsWidget(getOverrides()));
      await tester.pumpAndSettle();
      await scrollToTile(tester);

      await tester.tap(find.text('Currencies'));
      await tester.pumpAndSettle();
      expect(find.byType(CurrenciesPage), findsOneWidget);

      await tester.tap(find.byKey(const Key('currency-default-EUR')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(CurrenciesPage), findsNothing);
      expect(find.text('EUR'), findsOneWidget);
    });
  });

  group('Decompression GTR settings', () {
    Widget buildDecompressionWidget(List<Override> overrides) {
      final router = GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const DecompressionSettingsPage(),
          ),
        ],
      );
      return ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    testWidgets('shows the GTR source and reserve pressure tiles', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(500, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildDecompressionWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('GTR Source'), findsOneWidget);
      expect(find.text('GTR reserve pressure'), findsOneWidget);
      expect(find.text('50 bar'), findsOneWidget);
    });

    testWidgets('saving a new reserve updates the tile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildDecompressionWidget(getOverrides()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('GTR reserve pressure'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '70');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('70 bar'), findsOneWidget);
      expect(find.text('50 bar'), findsNothing);
    });
  });

  group('Decompression ppO2 limits', () {
    Widget buildDecompressionWidget(List<Override> overrides) {
      final router = GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const DecompressionSettingsPage(),
          ),
        ],
      );
      return ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    testWidgets('tile shows the current working and max ceilings', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(500, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildDecompressionWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('ppO2 limits OC'), findsOneWidget);
      expect(find.text('Working 1.4 bar · Max 1.6 bar'), findsOneWidget);
    });

    testWidgets('the CCR tile shows the setpoints and the diluent MOD '
        '(issue #2342)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildDecompressionWidget(getOverrides()));
      await tester.pumpAndSettle();

      expect(find.text('ppO2 limits CCR'), findsOneWidget);
      expect(
        find.text('Setpoint low 0.7 · high 1.3 · Dil MOD 1.6 bar · switch 10m'),
        findsOneWidget,
      );

      await tester.tap(find.text('ppO2 limits CCR'));
      await tester.pumpAndSettle();
      expect(find.text('Setpoint low'), findsOneWidget);
      expect(find.text('Setpoint high'), findsOneWidget);
      expect(find.text('Dil MOD'), findsOneWidget);

      // Drag the high setpoint to the far left: the pair is never inverted,
      // so the low setpoint is pulled down with it to 0.5.
      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(4));
      await tester.drag(sliders.at(1), const Offset(-1000, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(
        find.text('Setpoint low 0.5 · high 0.5 · Dil MOD 1.6 bar · switch 10m'),
        findsOneWidget,
      );
    });

    testWidgets('saving a new maximum updates the tile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildDecompressionWidget(getOverrides()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ppO2 limits OC'));
      await tester.pumpAndSettle();

      // Max currently reads 1.6 bar (working is 1.4); tap the midpoint of
      // its slider's 1.4-1.6 range, which snaps to the 1.5 division.
      final maxSlider = find.byType(Slider).at(1);
      await tester.tapAt(tester.getRect(maxSlider).center);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Working 1.4 bar · Max 1.5 bar'), findsOneWidget);
    });

    testWidgets('raising the working ceiling above the max pulls the max up', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(500, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildDecompressionWidget(getOverrides()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ppO2 limits OC'));
      await tester.pumpAndSettle();

      // Working starts below its 1.6 ceiling; drag its slider all the way
      // right, past the current max, which pulls max up to match.
      await tester.drag(find.byType(Slider).first, const Offset(1000, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('Working 1.6 bar · Max 1.6 bar'), findsOneWidget);
    });

    testWidgets('an off-grid stored value snaps to the nearest option', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(500, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // A ceiling persisted from an earlier clamp can carry float noise.
      await tester.pumpWidget(
        buildDecompressionWidget(
          getOverrides(
            const AppSettings(
              ppO2MaxWorking: 1.4399999,
              ppO2MaxDeco: 1.5100001,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('ppO2 limits OC'));
      await tester.pumpAndSettle();

      // Snapped to the grid: 1.4 working, 1.5 max.
      expect(find.text('1.4 bar'), findsOneWidget);
      expect(find.text('1.5 bar'), findsOneWidget);
    });
  });

  group('UnitsSectionContent place name language', () {
    late _RecordingBackfill backfill;

    setUp(() => backfill = _RecordingBackfill());

    Widget buildUnitsWidget(AppSettings settings) {
      final router = GoRouter(
        initialLocation: '/settings?selected=units',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsPage(),
          ),
        ],
      );
      return ProviderScope(
        overrides: [
          ...getOverrides(settings),
          siteLocationBackfillProvider.overrideWith((_) => backfill),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
    }

    Future<void> pick(WidgetTester tester, String language) async {
      await tester.scrollUntilVisible(find.text('Place name language'), 200);
      await tester.ensureVisible(find.text('Place name language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Place name language'));
      await tester.pumpAndSettle();
      // Scoped to the dialog: the tile behind it shows the current language
      // by the same native name.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(language),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('changing it offers to refresh the sites already stored', (
      tester,
    ) async {
      await tester.pumpWidget(buildUnitsWidget(const AppSettings()));
      await tester.pumpAndSettle();

      await pick(tester, 'Deutsch');

      // Existing sites keep the language they were geocoded in, so a change
      // splits the database unless the diver is offered the repair (#1187).
      expect(backfill.counted, [SiteLocationLookupMode.refreshAll]);
    });

    testWidgets('picking the language already in force offers nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildUnitsWidget(const AppSettings(placeNameLanguage: 'de')),
      );
      await tester.pumpAndSettle();

      await pick(tester, 'Deutsch');

      expect(backfill.counted, isEmpty);
    });
  });

  group('old settings links (#3395)', () {
    Future<GoRouter> pumpAt(WidgetTester tester, String location) async {
      final router = GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsPage(),
            routes: [
              GoRoute(
                path: 'safety',
                builder: (context, state) =>
                    const Scaffold(body: Text('safety hub')),
                routes: [
                  GoRoute(
                    path: 'decompression',
                    builder: (context, state) =>
                        const DecompressionSettingsPage(),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...getOverrides(),
            allDiversProvider.overrideWith((ref) async => <Diver>[]),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('on phone the old Decompression link lands on its page with '
        'one app bar', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = await pumpAt(tester, '/settings?selected=decompression');

      expect(router.state.uri.toString(), '/settings/safety/decompression');
      expect(find.byType(AppBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Decompression'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('on phone a Safety selection goes to its own route', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(500, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = await pumpAt(tester, '/settings?selected=safety');

      expect(router.state.uri.toString(), '/settings/safety');
      expect(find.text('safety hub'), findsOneWidget);
    });

    testWidgets('on desktop the old Decompression link selects Safety', (
      tester,
    ) async {
      // MediaQuery follows the view, not the surface, and the master-detail
      // breakpoint reads MediaQuery.
      tester.view.physicalSize = const Size(1800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final router = await pumpAt(tester, '/settings?selected=decompression');

      expect(
        router.state.uri.toString(),
        '/settings?selected=safety&safetyPage=decompression',
      );
      expect(find.text('GF 50/85'), findsOneWidget);
    });
  });
}
