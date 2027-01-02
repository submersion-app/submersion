import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'package:drift/drift.dart';
import 'package:submersion/features/insights/domain/trend_gap_threshold.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain
    show TurnPressureRule;
import 'package:submersion/features/equipment/domain/models/equipment_default_view.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/settings/data/repositories/dive_incidents_shown_store.dart';
import 'package:submersion/features/settings/data/repositories/list_arrangement_columns.dart';
import 'package:submersion/features/settings/data/repositories/profile_metric_color_columns.dart';
import 'package:submersion/core/built_ins/hidden_built_ins_codec.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/constants/place_name_language.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/dive_detail_section_defaults.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/device_local_fields.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_color_schemes.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

part 'diver_settings_incidents_shown.dart';
part 'diver_settings_dive_detail_order.dart';

class DiverSettingsRepository {
  /// [syncRepository] is for tests that fail a clock stamp.
  DiverSettingsRepository({SyncRepository? syncRepository})
    : _syncRepository = syncRepository ?? SyncRepository();

  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository;
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(DiverSettingsRepository);
  final _incidentsShown = DiveIncidentsShownStore();

  /// Fires after any write to a diver's settings row, including the rows a
  /// sync applies from another device, and after any write to the `settings`
  /// table.
  Stream<void> watchSettingsChanges() {
    final db = DatabaseService.instance.databaseOrNull;
    if (db == null) return const Stream.empty();
    // The settings table too: [getSettingsForDiver] reads the key that keeps
    // the Near-misses choice (see DiveIncidentsShownStore), and a sync can
    // bring that key after the row it corrects.
    return db.tableUpdates(
      TableUpdateQuery.allOf([
        TableUpdateQuery.onTable(db.diverSettings),
        TableUpdateQuery.onTable(db.settings),
      ]),
    );
  }

  /// The diver's rows, the one every read uses first.
  ///
  /// `diver_settings` has no unique index on `diver_id`, and sync merges its
  /// rows by id, so two devices that each created a row for the diver before
  /// syncing leave both behind (issue #3343). A read that expected one row
  /// then threw "Too many elements". The newest row wins: one with an HLC
  /// over one without, then the later clock (its packed form sorts as it
  /// compares), then updatedAt, with the id breaking a tie so that every
  /// device picks the same one.
  SimpleSelectStatement<$DiverSettingsTable, DiverSetting> _rowsNewestFirst(
    String diverId,
  ) => _db.select(_db.diverSettings)
    ..where((t) => t.diverId.equals(diverId))
    ..orderBy(_newestFirst);

  /// The order [_rowsNewestFirst] reads a diver's rows in.
  static final List<OrderClauseGenerator<$DiverSettingsTable>> _newestFirst = [
    (t) => OrderingTerm.asc(t.hlc.isNull()),
    (t) => OrderingTerm.desc(t.hlc),
    (t) => OrderingTerm.desc(t.updatedAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  /// The diver's settings row, or null when there is none. See
  /// [_rowsNewestFirst] for which row wins when sync has left two.
  Future<DiverSetting?> _rowFor(String diverId) =>
      (_rowsNewestFirst(diverId)..limit(1)).getSingleOrNull();

  /// Deletes every settings row of [diverId] but the one [_rowFor] reads,
  /// with a tombstone for each so that peers drop it too (issue #3343).
  ///
  /// A failure is logged, not thrown: the reads already pick the right row,
  /// so a duplicate left in place costs nothing but this retry next load.
  Future<void> _dropDuplicateRows(String diverId) async {
    try {
      // Read inside the transaction, so the level carried is the one the
      // rows hold as they are dropped.
      String? kept;
      var duplicateIds = const <String>[];
      await _db.transaction(() async {
        final rows = await _rowsNewestFirst(diverId).get();
        if (rows.length < 2) return;
        kept = rows.first.id;
        duplicateIds = [for (final row in rows.skip(1)) row.id];
        // The row kept is the one with the newest row clock, but the naming
        // level merges by its own clock (issue #5844): a twin may hold the
        // only level, or one that outranks the kept row's. It moves to the
        // kept row with the clock it was chosen under, so a later choice
        // made elsewhere still wins over it, and the row is queued without a
        // new clock: the export takes pending rows too.
        const level = SyncFactGroups.diverSettingsNamingLevel;
        final best = winningFactCopy([
          for (final row in rows) row.toJson(),
        ], level);
        if (best != null && best['id'] != kept) {
          await (_db.update(
            _db.diverSettings,
          )..where((t) => t.id.equals(kept!))).write(
            DiverSettingsCompanion(
              marineLifeNamingLevel: Value(
                best['marineLifeNamingLevel'] as String?,
              ),
              marineLifeNamingLevelAdopted: Value(
                best['marineLifeNamingLevelAdopted'] as bool?,
              ),
              marineLifeNamingLevelHlc: Value(
                best['marineLifeNamingLevelHlc'] as String?,
              ),
            ),
          );
          await _syncRepository.markRecordPending(
            entityType: 'diverSettings',
            recordId: kept!,
            localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
            stampClock: false,
          );
        }
        await (_db.delete(
          _db.diverSettings,
        )..where((t) => t.id.isIn(duplicateIds))).go();
        await _syncRepository.logDeletions(
          entityType: 'diverSettings',
          recordIds: duplicateIds,
        );
      });
      if (kept == null) return;
      SyncEventBus.notifyLocalChange();
      _log.warning(
        'Dropped ${duplicateIds.length} duplicate settings row(s) for diver '
        '$diverId, keeping $kept',
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to drop duplicate settings rows for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Get settings for a specific diver
  Future<AppSettings?> getSettingsForDiver(String diverId) async {
    try {
      final row = await _rowFor(diverId);
      if (row == null) return null;
      // A list an older build saved has no Near-misses entry; the diver's
      // choice is kept apart for that case (see DiveIncidentsShownStore).
      // Then an order the diver never arranged follows the current default
      // (issue #5940).
      return _withResolvedOrder(
        await _withIncidentsShown(diverId, row, _mapRowToAppSettings(row)),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get settings for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// True when the diver's settings row exists AND has ever stored a
  /// seascape appearance. Drives the one-time adoption of the legacy
  /// device-local pref: a null column marks a pre-v151 row (or a diver
  /// with no row yet), the only cases where the pref may seed the value.
  Future<bool> hasSeascapeAppearance(String diverId) async {
    final row = await _rowFor(diverId);
    return row?.seascapeAppearance != null;
  }

  /// Which of the diver's settings columns that adopt a device-local pref
  /// (v262, issue #2948) have never held a value. A missing row counts as
  /// unset for both: the load creates it with both columns null.
  Future<
    ({
      bool pscrRatio,
      bool profileMetricsFollowViewport,
      bool profileZoomTimeOnly,
      bool marineLifeNamingLevel,
    })
  >
  unsetAdoptableColumns(String diverId) async {
    final row = await _rowFor(diverId);
    return (
      pscrRatio: row?.pscrRatio == null,
      profileMetricsFollowViewport: row?.profileMetricsFollowViewport == null,
      profileZoomTimeOnly: row?.profileZoomTimeOnly == null,
      marineLifeNamingLevel: row?.marineLifeNamingLevel == null,
    );
  }

  /// Stores this device's pref values into the diver's row (v262, issue
  /// #2948), each non-null one, whether or not it equals the default, and
  /// only into a column that is still null: a value a sync applied since the
  /// caller probed always wins. The diff in [updateSettingsForDiver] cannot
  /// do this: a null column reads as the default, so a default-valued pref
  /// would look like no change. Returns whether any column was written;
  /// only then is the row queued for sync. The marine life naming level
  /// moves only its own clock (issue #5844), the others the row clock.
  Future<bool> adoptDeviceLocalValues(
    String diverId, {
    double? pscrRatio,
    bool? profileMetricsFollowViewport,
    bool? profileZoomTimeOnly,
    String? marineLifeNamingLevel,
  }) async {
    if (pscrRatio == null &&
        profileMetricsFollowViewport == null &&
        profileZoomTimeOnly == null &&
        marineLifeNamingLevel == null) {
      return false;
    }
    try {
      // Keyed on the diver like updateSettingsForDiver, so twins collapse
      // first for the same reason (issue #3343).
      await _dropDuplicateRows(diverId);
      // One transaction: both columns and the sync mark land together, and
      // the table-updates stream fires once.
      final adopted = await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        // When the row was last written, read before the writes below move
        // it: the honest clock for a row with none.
        final lastWrittenAt = (await _rowFor(diverId))?.updatedAt;
        var written = 0;
        if (pscrRatio != null) {
          written +=
              await (_db.update(_db.diverSettings)..where(
                    (t) => t.diverId.equals(diverId) & t.pscrRatio.isNull(),
                  ))
                  .write(
                    DiverSettingsCompanion(
                      pscrRatio: Value(pscrRatio),
                      updatedAt: Value(now),
                    ),
                  );
        }
        if (profileMetricsFollowViewport != null) {
          written +=
              await (_db.update(_db.diverSettings)..where(
                    (t) =>
                        t.diverId.equals(diverId) &
                        t.profileMetricsFollowViewport.isNull(),
                  ))
                  .write(
                    DiverSettingsCompanion(
                      profileMetricsFollowViewport: Value(
                        profileMetricsFollowViewport,
                      ),
                      updatedAt: Value(now),
                    ),
                  );
        }
        if (profileZoomTimeOnly != null) {
          written +=
              await (_db.update(_db.diverSettings)..where(
                    (t) =>
                        t.diverId.equals(diverId) &
                        t.profileZoomTimeOnly.isNull(),
                  ))
                  .write(
                    DiverSettingsCompanion(
                      profileZoomTimeOnly: Value(profileZoomTimeOnly),
                      updatedAt: Value(now),
                    ),
                  );
        }
        // The naming level stamps only its own clock (issue #5844), so
        // adopting it never makes this device's copy of the other settings
        // the newest row. A row with no row clock (from before the HLC
        // rollout) gets an honest one, from when it was last written before
        // this adoption (see _markSettingsPending).
        var levelWritten = 0;
        if (marineLifeNamingLevel != null) {
          levelWritten =
              await (_db.update(_db.diverSettings)..where(
                    (t) =>
                        t.diverId.equals(diverId) &
                        t.marineLifeNamingLevel.isNull(),
                  ))
                  .write(
                    DiverSettingsCompanion(
                      marineLifeNamingLevel: Value(marineLifeNamingLevel),
                      // Carried over, not chosen: any level the diver
                      // chooses outranks it (issue #5844).
                      marineLifeNamingLevelAdopted: const Value(true),
                      updatedAt: Value(now),
                    ),
                  );
        }
        if (written == 0 && levelWritten == 0) return false;
        await _markSettingsPending(
          diverId,
          now,
          notify: false,
          rowClock: written > 0,
          namingLevelClock: levelWritten > 0,
          lastWrittenAt: lastWrittenAt,
        );
        return true;
      });
      if (adopted) {
        // After the commit, so a sync it starts sees the adopted values.
        SyncEventBus.notifyLocalChange();
        _log.info('Adopted device-local settings for diver: $diverId');
      }
      return adopted;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to adopt device-local settings for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Create default settings for a diver
  Future<AppSettings> createSettingsForDiver(
    String diverId, {
    AppSettings? settings,
  }) async {
    try {
      final id = _uuid.v4();
      final now = DateTime.now().millisecondsSinceEpoch;
      final s = settings ?? const AppSettings();

      await _db
          .into(_db.diverSettings)
          .insert(
            withProfileMetricColors(
              DiverSettingsCompanion(
                id: Value(id),
                diverId: Value(diverId),
                depthUnit: Value(s.depthUnit.name),
                temperatureUnit: Value(s.temperatureUnit.name),
                pressureUnit: Value(s.pressureUnit.name),
                volumeUnit: Value(s.volumeUnit.name),
                weightUnit: Value(s.weightUnit.name),
                altitudeUnit: Value(s.altitudeUnit.name),
                distanceUnit: Value(s.distanceUnit.name),
                gasConsumptionDisplay: Value(s.gasConsumptionDisplay.name),
                gasModel: Value(s.gasModel.name),
                defaultPlannerWaterType: Value(s.defaultPlannerWaterType.name),
                defaultCurrency: Value(s.defaultCurrency),
                preferredCurrencyCodes: Value(
                  encodePreferredCurrencyCodes(s.preferredCurrencyCodes),
                ),
                visibilityScalePreset: Value(s.visibilityScalePreset.name),
                visibilityScaleExcellentM: Value(s.visibilityScaleExcellentM),
                visibilityScaleGoodM: Value(s.visibilityScaleGoodM),
                visibilityScaleModerateM: Value(s.visibilityScaleModerateM),
                visibilityScaleFreshPreset: Value(
                  s.visibilityScaleFreshPreset?.name,
                ),
                visibilityScaleFreshExcellentM: Value(
                  s.visibilityScaleFreshExcellentM,
                ),
                visibilityScaleFreshGoodM: Value(s.visibilityScaleFreshGoodM),
                visibilityScaleFreshModerateM: Value(
                  s.visibilityScaleFreshModerateM,
                ),
                visibilityScaleBrackishPreset: Value(
                  s.visibilityScaleBrackishPreset?.name,
                ),
                visibilityScaleBrackishExcellentM: Value(
                  s.visibilityScaleBrackishExcellentM,
                ),
                visibilityScaleBrackishGoodM: Value(
                  s.visibilityScaleBrackishGoodM,
                ),
                visibilityScaleBrackishModerateM: Value(
                  s.visibilityScaleBrackishModerateM,
                ),
                coordinateFormat: Value(s.coordinateFormat.name),
                seascapeAppearance: Value(s.seascapeAppearance.encode()),
                seascapeVerticalExaggerationOverrides: Value(
                  _encodeExaggerationOverrides(
                    s.seascapeVerticalExaggerationOverrides,
                  ),
                ),
                timeFormat: Value(s.timeFormat.name),
                dateFormat: Value(s.dateFormat.name),
                firstDayOfWeek: Value(s.firstDayOfWeek.name),
                themeMode: Value(_themeModeToString(s.themeMode)),
                themePreset: Value(s.themePresetId),
                accentNavIcons: Value(s.accentNavIcons),
                accentSectionHeaders: Value(s.accentSectionHeaders),
                accentListIcons: Value(s.accentListIcons),
                locale: Value(s.locale),
                placeNameLanguage: Value(s.placeNameLanguage),
                defaultDiveType: Value(s.defaultDiveType),
                defaultTankVolume: Value(s.defaultTankVolume),
                defaultStartPressure: Value(s.defaultStartPressure),
                defaultTankPreset: Value(s.defaultTankPreset),
                applyDefaultTankToImports: Value(s.applyDefaultTankToImports),
                suggestRegulatorFromLastDive: Value(
                  s.suggestRegulatorFromLastDive,
                ),
                gfLow: Value(s.gfLow),
                gfHigh: Value(s.gfHigh),
                plannerBailoutGfEnabled: Value(s.plannerBailoutGfEnabled),
                plannerBailoutGfLow: Value(s.plannerBailoutGfLow),
                plannerBailoutGfHigh: Value(s.plannerBailoutGfHigh),
                ppO2MaxWorking: Value(s.ppO2MaxWorking),
                ppO2MaxDeco: Value(s.ppO2MaxDeco),
                ppO2DecoBandsEnabled: Value(s.ppO2DecoBandsEnabled),
                ppO2DecoBand1: Value(s.ppO2DecoBand1),
                ppO2DecoBand2: Value(s.ppO2DecoBand2),
                ppO2DecoBand3: Value(s.ppO2DecoBand3),
                maxO2DepthEnabled: Value(s.maxO2DepthEnabled),
                maxO2DepthMeters: Value(s.maxO2DepthMeters),
                ccrSetpointLow: Value(s.ccrSetpointLow),
                ccrSetpointHigh: Value(s.ccrSetpointHigh),
                ccrSetpointSwitchDepth: Value(s.ccrSetpointSwitchDepth),
                ccrAscentSetpointStages: Value(
                  _ascentStagesColumn(s.ccrAscentSetpointStages),
                ),
                ccrDiluentModPpO2: Value(s.ccrDiluentModPpO2),
                cnsWarningThreshold: Value(s.cnsWarningThreshold),
                ascentRateWarning: Value(s.ascentRateWarning),
                ascentRateCritical: Value(s.ascentRateCritical),
                showCeilingOnProfile: Value(s.showCeilingOnProfile),
                showDecoStopsOnProfile: Value(s.showDecoStopsOnProfile),
                safetyReviewEnabled: Value(s.safetyReviewEnabled),
                safetyReviewDisabledRules: Value(
                  _encodeDisabledRules(s.safetyReviewDisabledRules),
                ),
                noFlyPreset: Value(s.noFlyPreset.dbValue),
                coldWaterThresholdC: Value(s.coldWaterThresholdC),
                deepDiveThresholdM: Value(s.deepDiveThresholdM),
                highO2ThresholdPercent: Value(s.highO2ThresholdPercent),
                conditionEngineEnabled: Value(s.conditionEngineEnabled),
                conditionDisabledRules: Value(
                  _encodeDisabledRules(s.conditionDisabledRules),
                ),
                insightsMutedObservationRules: Value(
                  _encodeDisabledRules(s.insightsMutedObservationRules),
                ),
                equipmentDefaultStatuses: Value(
                  encodeEquipmentDefaultStatuses(s.equipmentDefaultStatuses),
                ),
                hiddenChamberIds: Value(
                  _encodeDisabledRules(s.hiddenChamberIds),
                ),
                emergencyRegion: Value(s.emergencyRegion),
                hiddenTankPresetIds: Value(
                  _encodeDisabledRules(s.hiddenTankPresetIds),
                ),
                hiddenBuiltInIds: Value(
                  encodeHiddenBuiltIns(s.hiddenBuiltInIds),
                ),
                showAscentRateColors: Value(s.showAscentRateColors),
                showNdlOnProfile: Value(s.showNdlOnProfile),
                lastStopDepth: Value(s.lastStopDepth),
                decoStopIncrement: Value(s.decoStopIncrement),
                ascentGasSet: Value(s.ascentGasSet.index),
                o2Narcotic: Value(s.o2Narcotic),
                endLimit: Value(s.endLimit),
                icdWarningsEnabled: Value(s.icdWarningsEnabled),
                defaultNdlSource: Value(s.defaultNdlSource.toInt()),
                defaultDecoStopSource: Value(s.defaultDecoStopSource.toInt()),
                defaultTtsSource: Value(s.defaultTtsSource.toInt()),
                defaultCnsSource: Value(s.defaultCnsSource.toInt()),
                defaultGtrSource: Value(s.defaultGtrSource.toInt()),
                gtrReservePressure: Value(s.gtrReservePressure),
                cnsCalculationMethod: Value(s.cnsCalculationMethod.dbValue),
                showDepthColoredDiveCards: Value(s.showDepthColoredDiveCards),
                cardColorAttribute: Value(s.cardColorAttribute.name),
                diveListViewMode: Value(s.diveListViewMode.name),
                groupTripsInDiveList: Value(s.groupTripsInDiveList),
                autoTagImports: Value(s.autoTagImports),
                downloadsFollowComputerOwner: Value(
                  s.downloadsFollowComputerOwner,
                ),
                omitUnusedOcGases: Value(s.omitUnusedOcGases),
                siteListViewMode: Value(s.siteListViewMode.name),
                tripListViewMode: Value(s.tripListViewMode.name),
                equipmentListViewMode: Value(s.equipmentListViewMode.name),
                buddyListViewMode: Value(s.buddyListViewMode.name),
                diveCenterListViewMode: Value(s.diveCenterListViewMode.name),
                certificationListViewMode: Value(
                  s.certificationListViewMode.name,
                ),
                courseListViewMode: Value(s.courseListViewMode.name),
                mapStyle: Value(s.mapStyle.name),
                mapSeamarks: Value(s.mapSeamarks),
                mapNoaaCharts: Value(s.mapNoaaCharts),
                siteMatchSensitivity: Value(s.siteMatchSensitivity.name),
                autoAssignSiteOnDownload: Value(s.autoAssignSiteOnDownload),
                usePhoneLocationForSite: Value(s.usePhoneLocationForSite),
                trimTankPressureAtSurfacing: Value(
                  s.trimTankPressureAtSurfacing,
                ),
                cardColorGradientPreset: Value(s.cardColorGradientPreset),
                cardColorGradientStart: Value(s.cardColorGradientStart),
                cardColorGradientEnd: Value(s.cardColorGradientEnd),
                tissueColorScheme: Value(s.tissueColorScheme.name),
                tissueVizMode: Value(s.tissueVizMode.name),
                showMapBackgroundOnDiveCards: Value(
                  s.showMapBackgroundOnDiveCards,
                ),
                showPhotoBackgroundOnDiveCards: Value(
                  s.showPhotoBackgroundOnDiveCards,
                ),
                cardPhotoOverlayDark: Value(s.cardPhotoOverlayDark),
                cardPhotoOverlayLight: Value(s.cardPhotoOverlayLight),
                showMapBackgroundOnSiteCards: Value(
                  s.showMapBackgroundOnSiteCards,
                ),
                showCountryFlags: Value(s.showCountryFlags),
                showDiveCountryFlags: Value(s.showDiveCountryFlags),
                showBuddyCountryFlags: Value(s.showBuddyCountryFlags),
                showTripCountryFlags: Value(s.showTripCountryFlags),
                showDiveCenterCountryFlags: Value(s.showDiveCenterCountryFlags),
                autoTripCover: Value(s.autoTripCover),
                showMaxDepthMarker: Value(s.showMaxDepthMarker),
                pinProfileOnScroll: Value(s.pinProfileOnScroll),
                showPressureThresholdMarkers: Value(
                  s.showPressureThresholdMarkers,
                ),
                defaultRightAxisMetric: Value(s.defaultRightAxisMetric.name),
                defaultShowTemperature: Value(s.defaultShowTemperature),
                defaultShowPressure: Value(s.defaultShowPressure),
                defaultShowHeartRate: Value(s.defaultShowHeartRate),
                defaultShowSac: Value(s.defaultShowSac),
                defaultShowEvents: Value(s.defaultShowEvents),
                defaultShowPpO2: Value(s.defaultShowPpO2),
                defaultShowPpN2: Value(s.defaultShowPpN2),
                defaultShowPpHe: Value(s.defaultShowPpHe),
                defaultShowGasDensity: Value(s.defaultShowGasDensity),
                defaultShowGf: Value(s.defaultShowGf),
                defaultShowSurfaceGf: Value(s.defaultShowSurfaceGf),
                defaultShowMeanDepth: Value(s.defaultShowMeanDepth),
                defaultShowTts: Value(s.defaultShowTts),
                defaultShowGtr: Value(s.defaultShowGtr),
                defaultShowCns: Value(s.defaultShowCns),
                defaultShowOtu: Value(s.defaultShowOtu),
                defaultShowGasSwitchMarkers: Value(
                  s.defaultShowGasSwitchMarkers,
                ),
                defaultShowLateGasSwitches: Value(s.defaultShowLateGasSwitches),
                defaultShowPhotoMarkers: Value(s.defaultShowPhotoMarkers),
                defaultShowGasTimeline: Value(s.defaultShowGasTimeline),
                defaultShowO2CellMv: Value(s.defaultShowO2CellMv),
                defaultShowCounterdiffusion: Value(
                  s.defaultShowCounterdiffusion,
                ),
                defaultShowBuoyancy: Value(s.defaultShowBuoyancy),
                defaultShowAveloBuoyancy: Value(s.defaultShowAveloBuoyancy),
                defaultShowAveloGasRemaining: Value(
                  s.defaultShowAveloGasRemaining,
                ),
                defaultShowComputerRmv: Value(s.defaultShowComputerRmv),
                defaultShowTrim: Value(s.defaultShowTrim),
                defaultShowDecoZone: Value(s.defaultShowDecoZone),
                favouriteDiveTypeIds: Value(
                  _encodeDisabledRules(s.favouriteDiveTypeIds),
                ),
                diveTypeOrder: Value(encodeDiveTypeOrder(s.diveTypeOrder)),
                diveRoleOrder: Value(encodeDiveTypeOrder(s.diveRoleOrder)),
                defaultShowEstimatedTankPressure: Value(
                  s.defaultShowEstimatedTankPressure,
                ),
                defaultShowAscentRateLine: Value(s.defaultShowAscentRateLine),
                notificationsEnabled: Value(s.notificationsEnabled),
                serviceReminderDays: Value(
                  _formatReminderDays(s.serviceReminderDays),
                ),
                tripServiceLeadDays: Value(s.tripServiceLeadDays),
                trendGapCollapseMonths: Value(s.trendGapThreshold.months),
                checklistRecheckMinutes: Value(s.checklistRecheckPause.minutes),
                reminderTime: Value(_formatReminderTime(s.reminderTime)),
                showDataSourceBadges: Value(s.showDataSourceBadges),
                showDiveFigure: Value(s.showDiveFigure),
                showModeledBuoyancy: Value(s.showModeledBuoyancy),
                autoColorCorrection: Value(s.autoColorCorrection),
                plannerDescentRate: Value(s.plannerDescentRate),
                plannerAscentRate: Value(s.plannerAscentRate),
                plannerIntermediateAscentRate: Value(
                  s.plannerIntermediateAscentRate,
                ),
                plannerShallowAscentRate: Value(s.plannerShallowAscentRate),
                plannerFinalAscentRate: Value(s.plannerFinalAscentRate),
                plannerGasSwitchStopSeconds: Value(
                  s.plannerGasSwitchStopSeconds,
                ),
                plannerSacBottom: Value(s.plannerSacBottom),
                plannerSacDeco: Value(s.plannerSacDeco),
                plannerSacStressedFactor: Value(s.plannerSacStressedFactor),
                plannerBuddyFactor: Value(s.plannerBuddyFactor),
                plannerHypercapniaEnabled: Value(s.plannerHypercapniaEnabled),
                plannerHypercapniaFactor: Value(s.plannerHypercapniaFactor),
                plannerHypercapniaMinutes: Value(s.plannerHypercapniaMinutes),
                plannerProblemSolvingMinutes: Value(
                  s.plannerProblemSolvingMinutes,
                ),
                plannerBestMixEndMeters: Value(s.plannerBestMixEndMeters),
                plannerDeviationDepthDelta: Value(s.plannerDeviationDepthDelta),
                plannerDeviationTimeMinutes: Value(
                  s.plannerDeviationTimeMinutes,
                ),
                plannerBatteryReserveFraction: Value(
                  s.plannerBatteryReserveFraction,
                ),
                plannerWalkSpeedMps: Value(s.plannerWalkSpeedMps),
                plannerScrInjectionRate: Value(s.plannerScrInjectionRate),
                plannerScrVo2: Value(s.plannerScrVo2),
                plannerPscrVo2: Value(s.plannerPscrVo2),
                plannerTurnPressureRule: Value(s.plannerTurnPressureRule?.name),
                plannerTurnPressureFraction: Value(
                  s.plannerTurnPressureFraction,
                ),
                plannerAirBreakO2Seconds: Value(s.plannerAirBreakO2Seconds),
                plannerAirBreakBreakSeconds: Value(
                  s.plannerAirBreakBreakSeconds,
                ),
                plannerReservePressure: Value(s.plannerReservePressure),
                plannerBailoutResidualPressure: Value(
                  s.plannerBailoutResidualPressure,
                ),
                plannerBailoutDemandMarginPercent: Value(
                  s.plannerBailoutDemandMarginPercent,
                ),
                showProfilePanelInTableView: Value(
                  s.showProfilePanelInTableView,
                ),
                showDetailsPaneDives: Value(s.showDetailsPaneDives),
                showDetailsPaneSites: Value(s.showDetailsPaneSites),
                showDetailsPaneBuddies: Value(s.showDetailsPaneBuddies),
                showDetailsPaneTrips: Value(s.showDetailsPaneTrips),
                showDetailsPaneEquipment: Value(s.showDetailsPaneEquipment),
                showDetailsPaneDiveCenters: Value(s.showDetailsPaneDiveCenters),
                showDetailsPaneCertifications: Value(
                  s.showDetailsPaneCertifications,
                ),
                showDetailsPaneCourses: Value(s.showDetailsPaneCourses),
                diveDetailSections: Value(
                  DiveDetailSectionConfig.sectionsToJson(s.diveDetailSections),
                ),
                diveDetailOrderCustomised: Value(s.diveDetailOrderCustomised),
                diveDetailLayout: Value(s.diveDetailLayout.name),
                siteDetailSections: Value(
                  SiteDetailSectionConfig.sectionsToJson(s.siteDetailSections),
                ),
                siteDetailLayout: Value(s.siteDetailLayout.name),
                equipmentDetailSections: Value(
                  EquipmentDetailSectionConfig.sectionsToJson(
                    s.equipmentDetailSections,
                  ),
                ),
                hasAcceptedPlanningDisclaimer: Value(
                  s.hasAcceptedPlanningDisclaimer,
                ),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
              s.profileMetricColors,
            ).withListArrangements(s.listArrangements),
          );

      await _syncRepository.markRecordPending(
        entityType: 'diverSettings',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      await _recordIncidentsShown(diverId, s.diveDetailSections);

      _log.info('Created settings for diver: $diverId');
      return s;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create settings for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update settings for a diver.
  ///
  /// The row merges across devices as a whole, last writer wins, so writing
  /// every column from a copy read before a sync would undo whatever a peer
  /// changed since (issue #2946). Given [previous], the settings this caller
  /// last read or stored, only the columns where [settings] differs from it
  /// are written, and nothing at all (no new clock, nothing queued to sync)
  /// when none does. Without it every column is written. A change to
  /// device-local columns alone ([deviceLocalSyncColumns]) is written
  /// without a new clock and queues nothing.
  Future<void> updateSettingsForDiver(
    String diverId,
    AppSettings settings, {
    AppSettings? previous,
  }) async {
    try {
      // The writes below key on the diver, so a twin row a sync delivered
      // since the load would take the write too and tie with the row the
      // reads use (issue #3343).
      await _dropDuplicateRows(diverId);
      final columns = _storedColumns(settings).toColumns(false);
      final changed = previous == null
          ? columns
          : _changedColumns(_storedColumns(previous).toColumns(false), columns);
      if (changed.isEmpty) return;
      // A device-local value never syncs (issue #2947). Stamping the row
      // for one would republish this device's copy of every synced column
      // with a newer clock, which could undo a peer's change, so only the
      // value is written.
      if (changed.keys.every(
        (name) => isDeviceLocalColumn('diverSettings', name),
      )) {
        await (_db.update(_db.diverSettings)
              ..where((t) => t.diverId.equals(diverId)))
            .write(RawValuesInsertable<DiverSetting>(changed));
        _log.info('Updated device-local settings for diver: $diverId');
        return;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      // A level saved here is the diver's choice, which outranks one
      // carried over from an old preference (issue #5844).
      final choseLevel = changed.containsKey('marine_life_naming_level');
      // The value and its clocks land in one transaction (issue #5844): a
      // sync applying a peer's value between them would take the new clock.
      await _db.transaction(() async {
        // When the row was last written, read before this write moves it:
        // the honest clock for a row with none (see _markSettingsPending).
        final row = await _rowFor(diverId);
        final lastWrittenAt = row?.updatedAt;
        // A list arrangement change stamps only its own clock (issue #3748):
        // stamping the row clock for a sort would republish this device's
        // copy of every other setting over a peer's newer change. The marine
        // life naming level does the same (issue #5844).
        final arrangement = SyncFactGroups.diverSettingsListArrangement.columns;
        final namingLevel = SyncFactGroups.diverSettingsNamingLevel.columns;
        final synced = changed.keys.where(
          (name) => !isDeviceLocalColumn('diverSettings', name),
        );
        final rowClock = !synced.every(
          (name) =>
              arrangement.containsValue(name) ||
              namingLevel.containsValue(name),
        );
        // A save that stamps the row clock anyway also brings the stored
        // dive detail order up to the one the page shows (issue #5940),
        // judged against the row this transaction writes.
        final catchUp = rowClock
            ? await _diveDetailOrderCatchUp(diverId, row, settings, columns)
            : const <String, Expression<Object>>{};
        await (_db.update(
          _db.diverSettings,
        )..where((t) => t.diverId.equals(diverId))).write(
          RawValuesInsertable<DiverSetting>({
            ...catchUp,
            ...changed,
            ...DiverSettingsCompanion(
              updatedAt: Value(now),
              marineLifeNamingLevelAdopted: choseLevel
                  ? const Value(false)
                  : const Value.absent(),
            ).toColumns(false),
          }),
        );
        await _markSettingsPending(
          diverId,
          now,
          rowClock: rowClock,
          arrangementClock: synced.any(arrangement.containsValue),
          namingLevelClock: synced.any(namingLevel.containsValue),
          notify: false,
          lastWrittenAt: lastWrittenAt,
        );
      });
      // After the commit, so a sync it starts sees the write.
      SyncEventBus.notifyLocalChange();
      if (changed.containsKey('dive_detail_sections')) {
        await _recordIncidentsShown(diverId, settings.diveDetailSections);
      }
      _log.info('Updated settings for diver: $diverId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update settings for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Queues the diver's settings row for sync after a write at [now], and
  /// unless [notify] is false (a caller inside a transaction notifies after
  /// its commit) tells the sync scheduler.
  ///
  /// [rowClock], [arrangementClock] and [namingLevelClock] say which clocks
  /// the write moves: the row clock for any setting outside the groups, a
  /// group's own clock for a list arrangement (issue #3748) or the marine
  /// life naming level (issue #5844).
  ///
  /// A row with no row clock (from before the HLC rollout) takes one: a
  /// fresh one when [rowClock] is set, else, given [lastWrittenAt], an
  /// honest one from when the row was last written, so a group-only write
  /// never makes the row's stale settings the newest while its group still
  /// orders against a peer's (issue #5844). Without [lastWrittenAt] it takes
  /// a fresh one, as before.
  Future<void> _markSettingsPending(
    String diverId,
    int now, {
    bool notify = true,
    bool rowClock = true,
    bool arrangementClock = false,
    bool namingLevelClock = false,
    int? lastWrittenAt,
  }) async {
    final row = await _rowFor(diverId);
    if (row == null) return;
    final groups = [
      if (arrangementClock) SyncFactGroups.diverSettingsListArrangement,
      if (namingLevelClock) SyncFactGroups.diverSettingsNamingLevel,
    ];
    // A row with no row clock (from before the HLC rollout, never edited
    // since) cannot be ordered against a peer, whose updatedAt fallback would
    // then take this whole row, stale settings included. Give it one now.
    final honestClock = !rowClock && row.hlc == null && lastWrittenAt != null;
    if (honestClock) {
      await (_db.update(
        _db.diverSettings,
      )..where((t) => t.id.equals(row.id) & t.hlc.isNull())).write(
        DiverSettingsCompanion(
          hlc: Value(
            Hlc(
              lastWrittenAt,
              0,
              await _syncRepository.getDeviceId(),
            ).toString(),
          ),
        ),
      );
    }
    if (rowClock || (row.hlc == null && !honestClock)) {
      await _syncRepository.markRecordPending(
        entityType: 'diverSettings',
        recordId: row.id,
        localUpdatedAt: now,
        alsoStamp: groups,
      );
    } else {
      for (final group in groups) {
        await _syncRepository.markFactsPending(
          entityType: 'diverSettings',
          recordId: row.id,
          localUpdatedAt: now,
          group: group,
        );
      }
    }
    if (notify) SyncEventBus.notifyLocalChange();
  }

  /// Whether [a] and [b] store the same values in a diver's settings row.
  /// Device-local preferences, which have no column, are not compared.
  static bool storesSameSettings(AppSettings a, AppSettings b) =>
      _changedColumns(
        _storedColumns(a).toColumns(false),
        _storedColumns(b).toColumns(false),
      ).isEmpty;

  /// The entries of [after] whose value differs from [before]'s.
  static Map<String, Expression<Object>> _changedColumns(
    Map<String, Expression<Object>> before,
    Map<String, Expression<Object>> after,
  ) => {
    for (final entry in after.entries)
      if (before[entry.key] != entry.value) entry.key: entry.value,
  };

  /// The columns of a diver's settings row that hold [settings], without the
  /// row's identity and clocks.
  static DiverSettingsCompanion _storedColumns(
    AppSettings settings,
  ) => withProfileMetricColors(
    DiverSettingsCompanion(
      depthUnit: Value(settings.depthUnit.name),
      temperatureUnit: Value(settings.temperatureUnit.name),
      pressureUnit: Value(settings.pressureUnit.name),
      volumeUnit: Value(settings.volumeUnit.name),
      weightUnit: Value(settings.weightUnit.name),
      altitudeUnit: Value(settings.altitudeUnit.name),
      distanceUnit: Value(settings.distanceUnit.name),
      gasConsumptionDisplay: Value(settings.gasConsumptionDisplay.name),
      gasModel: Value(settings.gasModel.name),
      defaultPlannerWaterType: Value(settings.defaultPlannerWaterType.name),
      defaultCurrency: Value(settings.defaultCurrency),
      preferredCurrencyCodes: Value(
        encodePreferredCurrencyCodes(settings.preferredCurrencyCodes),
      ),
      visibilityScalePreset: Value(settings.visibilityScalePreset.name),
      visibilityScaleExcellentM: Value(settings.visibilityScaleExcellentM),
      visibilityScaleGoodM: Value(settings.visibilityScaleGoodM),
      visibilityScaleModerateM: Value(settings.visibilityScaleModerateM),
      visibilityScaleFreshPreset: Value(
        settings.visibilityScaleFreshPreset?.name,
      ),
      visibilityScaleFreshExcellentM: Value(
        settings.visibilityScaleFreshExcellentM,
      ),
      visibilityScaleFreshGoodM: Value(settings.visibilityScaleFreshGoodM),
      visibilityScaleFreshModerateM: Value(
        settings.visibilityScaleFreshModerateM,
      ),
      visibilityScaleBrackishPreset: Value(
        settings.visibilityScaleBrackishPreset?.name,
      ),
      visibilityScaleBrackishExcellentM: Value(
        settings.visibilityScaleBrackishExcellentM,
      ),
      visibilityScaleBrackishGoodM: Value(
        settings.visibilityScaleBrackishGoodM,
      ),
      visibilityScaleBrackishModerateM: Value(
        settings.visibilityScaleBrackishModerateM,
      ),
      coordinateFormat: Value(settings.coordinateFormat.name),
      seascapeAppearance: Value(settings.seascapeAppearance.encode()),
      seascapeVerticalExaggerationOverrides: Value(
        _encodeExaggerationOverrides(
          settings.seascapeVerticalExaggerationOverrides,
        ),
      ),
      timeFormat: Value(settings.timeFormat.name),
      dateFormat: Value(settings.dateFormat.name),
      firstDayOfWeek: Value(settings.firstDayOfWeek.name),
      themeMode: Value(_themeModeToString(settings.themeMode)),
      themePreset: Value(settings.themePresetId),
      accentNavIcons: Value(settings.accentNavIcons),
      accentSectionHeaders: Value(settings.accentSectionHeaders),
      accentListIcons: Value(settings.accentListIcons),
      locale: Value(settings.locale),
      placeNameLanguage: Value(settings.placeNameLanguage),
      defaultDiveType: Value(settings.defaultDiveType),
      defaultTankVolume: Value(settings.defaultTankVolume),
      defaultStartPressure: Value(settings.defaultStartPressure),
      defaultTankPreset: Value(settings.defaultTankPreset),
      applyDefaultTankToImports: Value(settings.applyDefaultTankToImports),
      suggestRegulatorFromLastDive: Value(
        settings.suggestRegulatorFromLastDive,
      ),
      gfLow: Value(settings.gfLow),
      gfHigh: Value(settings.gfHigh),
      plannerBailoutGfEnabled: Value(settings.plannerBailoutGfEnabled),
      plannerBailoutGfLow: Value(settings.plannerBailoutGfLow),
      plannerBailoutGfHigh: Value(settings.plannerBailoutGfHigh),
      ppO2MaxWorking: Value(settings.ppO2MaxWorking),
      ppO2MaxDeco: Value(settings.ppO2MaxDeco),
      ppO2DecoBandsEnabled: Value(settings.ppO2DecoBandsEnabled),
      ppO2DecoBand1: Value(settings.ppO2DecoBand1),
      ppO2DecoBand2: Value(settings.ppO2DecoBand2),
      ppO2DecoBand3: Value(settings.ppO2DecoBand3),
      maxO2DepthEnabled: Value(settings.maxO2DepthEnabled),
      maxO2DepthMeters: Value(settings.maxO2DepthMeters),
      ccrSetpointLow: Value(settings.ccrSetpointLow),
      ccrSetpointHigh: Value(settings.ccrSetpointHigh),
      ccrSetpointSwitchDepth: Value(settings.ccrSetpointSwitchDepth),
      ccrAscentSetpointStages: Value(
        _ascentStagesColumn(settings.ccrAscentSetpointStages),
      ),
      ccrDiluentModPpO2: Value(settings.ccrDiluentModPpO2),
      cnsWarningThreshold: Value(settings.cnsWarningThreshold),
      ascentRateWarning: Value(settings.ascentRateWarning),
      ascentRateCritical: Value(settings.ascentRateCritical),
      showCeilingOnProfile: Value(settings.showCeilingOnProfile),
      showDecoStopsOnProfile: Value(settings.showDecoStopsOnProfile),
      safetyReviewEnabled: Value(settings.safetyReviewEnabled),
      safetyReviewDisabledRules: Value(
        _encodeDisabledRules(settings.safetyReviewDisabledRules),
      ),
      noFlyPreset: Value(settings.noFlyPreset.dbValue),
      coldWaterThresholdC: Value(settings.coldWaterThresholdC),
      deepDiveThresholdM: Value(settings.deepDiveThresholdM),
      highO2ThresholdPercent: Value(settings.highO2ThresholdPercent),
      conditionEngineEnabled: Value(settings.conditionEngineEnabled),
      conditionDisabledRules: Value(
        _encodeDisabledRules(settings.conditionDisabledRules),
      ),
      insightsMutedObservationRules: Value(
        _encodeDisabledRules(settings.insightsMutedObservationRules),
      ),
      equipmentDefaultStatuses: Value(
        encodeEquipmentDefaultStatuses(settings.equipmentDefaultStatuses),
      ),
      hiddenChamberIds: Value(_encodeDisabledRules(settings.hiddenChamberIds)),
      emergencyRegion: Value(settings.emergencyRegion),
      hiddenTankPresetIds: Value(
        _encodeDisabledRules(settings.hiddenTankPresetIds),
      ),
      hiddenBuiltInIds: Value(encodeHiddenBuiltIns(settings.hiddenBuiltInIds)),
      showAscentRateColors: Value(settings.showAscentRateColors),
      showNdlOnProfile: Value(settings.showNdlOnProfile),
      lastStopDepth: Value(settings.lastStopDepth),
      decoStopIncrement: Value(settings.decoStopIncrement),
      ascentGasSet: Value(settings.ascentGasSet.index),
      o2Narcotic: Value(settings.o2Narcotic),
      endLimit: Value(settings.endLimit),
      icdWarningsEnabled: Value(settings.icdWarningsEnabled),
      defaultNdlSource: Value(settings.defaultNdlSource.toInt()),
      defaultDecoStopSource: Value(settings.defaultDecoStopSource.toInt()),
      defaultTtsSource: Value(settings.defaultTtsSource.toInt()),
      defaultCnsSource: Value(settings.defaultCnsSource.toInt()),
      defaultGtrSource: Value(settings.defaultGtrSource.toInt()),
      gtrReservePressure: Value(settings.gtrReservePressure),
      cnsCalculationMethod: Value(settings.cnsCalculationMethod.dbValue),
      showDepthColoredDiveCards: Value(settings.showDepthColoredDiveCards),
      cardColorAttribute: Value(settings.cardColorAttribute.name),
      diveListViewMode: Value(settings.diveListViewMode.name),
      groupTripsInDiveList: Value(settings.groupTripsInDiveList),
      autoTagImports: Value(settings.autoTagImports),
      downloadsFollowComputerOwner: Value(
        settings.downloadsFollowComputerOwner,
      ),
      omitUnusedOcGases: Value(settings.omitUnusedOcGases),
      siteListViewMode: Value(settings.siteListViewMode.name),
      tripListViewMode: Value(settings.tripListViewMode.name),
      equipmentListViewMode: Value(settings.equipmentListViewMode.name),
      buddyListViewMode: Value(settings.buddyListViewMode.name),
      diveCenterListViewMode: Value(settings.diveCenterListViewMode.name),
      certificationListViewMode: Value(settings.certificationListViewMode.name),
      courseListViewMode: Value(settings.courseListViewMode.name),
      pscrRatio: Value(settings.pscrRatio),
      profileMetricsFollowViewport: Value(
        settings.profileMetricsFollowViewport,
      ),
      profileZoomTimeOnly: Value(settings.profileZoomTimeOnly),
      marineLifeNamingLevel: Value(settings.marineLifeNamingLevel),
      mapStyle: Value(settings.mapStyle.name),
      mapSeamarks: Value(settings.mapSeamarks),
      mapNoaaCharts: Value(settings.mapNoaaCharts),
      siteMatchSensitivity: Value(settings.siteMatchSensitivity.name),
      autoAssignSiteOnDownload: Value(settings.autoAssignSiteOnDownload),
      usePhoneLocationForSite: Value(settings.usePhoneLocationForSite),
      trimTankPressureAtSurfacing: Value(settings.trimTankPressureAtSurfacing),
      cardColorGradientPreset: Value(settings.cardColorGradientPreset),
      cardColorGradientStart: Value(settings.cardColorGradientStart),
      cardColorGradientEnd: Value(settings.cardColorGradientEnd),
      tissueColorScheme: Value(settings.tissueColorScheme.name),
      tissueVizMode: Value(settings.tissueVizMode.name),
      showMapBackgroundOnDiveCards: Value(
        settings.showMapBackgroundOnDiveCards,
      ),
      showPhotoBackgroundOnDiveCards: Value(
        settings.showPhotoBackgroundOnDiveCards,
      ),
      cardPhotoOverlayDark: Value(settings.cardPhotoOverlayDark),
      cardPhotoOverlayLight: Value(settings.cardPhotoOverlayLight),
      showMapBackgroundOnSiteCards: Value(
        settings.showMapBackgroundOnSiteCards,
      ),
      showCountryFlags: Value(settings.showCountryFlags),
      showDiveCountryFlags: Value(settings.showDiveCountryFlags),
      showBuddyCountryFlags: Value(settings.showBuddyCountryFlags),
      showTripCountryFlags: Value(settings.showTripCountryFlags),
      showDiveCenterCountryFlags: Value(settings.showDiveCenterCountryFlags),
      autoTripCover: Value(settings.autoTripCover),
      showMaxDepthMarker: Value(settings.showMaxDepthMarker),
      pinProfileOnScroll: Value(settings.pinProfileOnScroll),
      showPressureThresholdMarkers: Value(
        settings.showPressureThresholdMarkers,
      ),
      defaultRightAxisMetric: Value(settings.defaultRightAxisMetric.name),
      defaultShowTemperature: Value(settings.defaultShowTemperature),
      defaultShowPressure: Value(settings.defaultShowPressure),
      defaultShowHeartRate: Value(settings.defaultShowHeartRate),
      defaultShowSac: Value(settings.defaultShowSac),
      defaultShowEvents: Value(settings.defaultShowEvents),
      defaultShowPpO2: Value(settings.defaultShowPpO2),
      defaultShowPpN2: Value(settings.defaultShowPpN2),
      defaultShowPpHe: Value(settings.defaultShowPpHe),
      defaultShowGasDensity: Value(settings.defaultShowGasDensity),
      defaultShowGf: Value(settings.defaultShowGf),
      defaultShowSurfaceGf: Value(settings.defaultShowSurfaceGf),
      defaultShowMeanDepth: Value(settings.defaultShowMeanDepth),
      defaultShowTts: Value(settings.defaultShowTts),
      defaultShowGtr: Value(settings.defaultShowGtr),
      defaultShowCns: Value(settings.defaultShowCns),
      defaultShowOtu: Value(settings.defaultShowOtu),
      defaultShowGasSwitchMarkers: Value(settings.defaultShowGasSwitchMarkers),
      defaultShowLateGasSwitches: Value(settings.defaultShowLateGasSwitches),
      defaultShowPhotoMarkers: Value(settings.defaultShowPhotoMarkers),
      defaultShowGasTimeline: Value(settings.defaultShowGasTimeline),
      defaultShowO2CellMv: Value(settings.defaultShowO2CellMv),
      defaultShowCounterdiffusion: Value(settings.defaultShowCounterdiffusion),
      defaultShowBuoyancy: Value(settings.defaultShowBuoyancy),
      defaultShowAveloBuoyancy: Value(settings.defaultShowAveloBuoyancy),
      defaultShowAveloGasRemaining: Value(
        settings.defaultShowAveloGasRemaining,
      ),
      defaultShowComputerRmv: Value(settings.defaultShowComputerRmv),
      defaultShowTrim: Value(settings.defaultShowTrim),
      defaultShowDecoZone: Value(settings.defaultShowDecoZone),
      favouriteDiveTypeIds: Value(
        _encodeDisabledRules(settings.favouriteDiveTypeIds),
      ),
      diveTypeOrder: Value(encodeDiveTypeOrder(settings.diveTypeOrder)),
      diveRoleOrder: Value(encodeDiveTypeOrder(settings.diveRoleOrder)),
      defaultShowEstimatedTankPressure: Value(
        settings.defaultShowEstimatedTankPressure,
      ),
      defaultShowAscentRateLine: Value(settings.defaultShowAscentRateLine),
      notificationsEnabled: Value(settings.notificationsEnabled),
      serviceReminderDays: Value(
        _formatReminderDays(settings.serviceReminderDays),
      ),
      tripServiceLeadDays: Value(settings.tripServiceLeadDays),
      trendGapCollapseMonths: Value(settings.trendGapThreshold.months),
      checklistRecheckMinutes: Value(settings.checklistRecheckPause.minutes),
      reminderTime: Value(_formatReminderTime(settings.reminderTime)),
      showDataSourceBadges: Value(settings.showDataSourceBadges),
      showDiveFigure: Value(settings.showDiveFigure),
      showModeledBuoyancy: Value(settings.showModeledBuoyancy),
      autoColorCorrection: Value(settings.autoColorCorrection),
      plannerDescentRate: Value(settings.plannerDescentRate),
      plannerAscentRate: Value(settings.plannerAscentRate),
      plannerIntermediateAscentRate: Value(
        settings.plannerIntermediateAscentRate,
      ),
      plannerShallowAscentRate: Value(settings.plannerShallowAscentRate),
      plannerFinalAscentRate: Value(settings.plannerFinalAscentRate),
      plannerGasSwitchStopSeconds: Value(settings.plannerGasSwitchStopSeconds),
      plannerSacBottom: Value(settings.plannerSacBottom),
      plannerSacDeco: Value(settings.plannerSacDeco),
      plannerSacStressedFactor: Value(settings.plannerSacStressedFactor),
      plannerBuddyFactor: Value(settings.plannerBuddyFactor),
      plannerHypercapniaEnabled: Value(settings.plannerHypercapniaEnabled),
      plannerHypercapniaFactor: Value(settings.plannerHypercapniaFactor),
      plannerHypercapniaMinutes: Value(settings.plannerHypercapniaMinutes),
      plannerProblemSolvingMinutes: Value(
        settings.plannerProblemSolvingMinutes,
      ),
      plannerBestMixEndMeters: Value(settings.plannerBestMixEndMeters),
      plannerDeviationDepthDelta: Value(settings.plannerDeviationDepthDelta),
      plannerDeviationTimeMinutes: Value(settings.plannerDeviationTimeMinutes),
      plannerBatteryReserveFraction: Value(
        settings.plannerBatteryReserveFraction,
      ),
      plannerWalkSpeedMps: Value(settings.plannerWalkSpeedMps),
      plannerScrInjectionRate: Value(settings.plannerScrInjectionRate),
      plannerScrVo2: Value(settings.plannerScrVo2),
      plannerPscrVo2: Value(settings.plannerPscrVo2),
      plannerTurnPressureRule: Value(settings.plannerTurnPressureRule?.name),
      plannerTurnPressureFraction: Value(settings.plannerTurnPressureFraction),
      plannerAirBreakO2Seconds: Value(settings.plannerAirBreakO2Seconds),
      plannerAirBreakBreakSeconds: Value(settings.plannerAirBreakBreakSeconds),
      plannerReservePressure: Value(settings.plannerReservePressure),
      plannerBailoutResidualPressure: Value(
        settings.plannerBailoutResidualPressure,
      ),
      plannerBailoutDemandMarginPercent: Value(
        settings.plannerBailoutDemandMarginPercent,
      ),
      showProfilePanelInTableView: Value(settings.showProfilePanelInTableView),
      showDetailsPaneDives: Value(settings.showDetailsPaneDives),
      showDetailsPaneSites: Value(settings.showDetailsPaneSites),
      showDetailsPaneBuddies: Value(settings.showDetailsPaneBuddies),
      showDetailsPaneTrips: Value(settings.showDetailsPaneTrips),
      showDetailsPaneEquipment: Value(settings.showDetailsPaneEquipment),
      showDetailsPaneDiveCenters: Value(settings.showDetailsPaneDiveCenters),
      showDetailsPaneCertifications: Value(
        settings.showDetailsPaneCertifications,
      ),
      showDetailsPaneCourses: Value(settings.showDetailsPaneCourses),
      diveDetailSections: Value(
        DiveDetailSectionConfig.sectionsToJson(settings.diveDetailSections),
      ),
      diveDetailOrderCustomised: Value(settings.diveDetailOrderCustomised),
      diveDetailLayout: Value(settings.diveDetailLayout.name),
      siteDetailSections: Value(
        SiteDetailSectionConfig.sectionsToJson(settings.siteDetailSections),
      ),
      siteDetailLayout: Value(settings.siteDetailLayout.name),
      equipmentDetailSections: Value(
        EquipmentDetailSectionConfig.sectionsToJson(
          settings.equipmentDetailSections,
        ),
      ),
      hasAcceptedPlanningDisclaimer: Value(
        settings.hasAcceptedPlanningDisclaimer,
      ),
    ),
    settings.profileMetricColors,
  ).withListArrangements(settings.listArrangements);

  /// Get or create settings for a diver (ensures settings always exist)
  Future<AppSettings> getOrCreateSettingsForDiver(
    String diverId, {
    AppSettings? defaultSettings,
  }) async {
    await _dropDuplicateRows(diverId);
    final existing = await getSettingsForDiver(diverId);
    if (existing != null) {
      return existing;
    }
    return createSettingsForDiver(diverId, settings: defaultSettings);
  }

  /// Delete settings for a diver
  Future<void> deleteSettingsForDiver(String diverId) async {
    try {
      final rows = await (_db.select(
        _db.diverSettings,
      )..where((t) => t.diverId.equals(diverId))).get();
      await (_db.delete(
        _db.diverSettings,
      )..where((t) => t.diverId.equals(diverId))).go();
      for (final row in rows) {
        await _syncRepository.logDeletion(
          entityType: 'diverSettings',
          recordId: row.id,
        );
      }
      SyncEventBus.notifyLocalChange();
      await forgetIncidentsShown(diverId);
      _log.info('Deleted settings for diver: $diverId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete settings for diver: $diverId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Helpers
  // ============================================================================

  static const _defaults = AppSettings();

  /// [settings] with the dive detail order the page shows and the flag that
  /// order implies (see `resolveDiveDetailOrder`). The next save that
  /// stamps the row clock writes both (see `_diveDetailOrderCatchUp`), so a
  /// device still on an older build then shows the same order. A save of a
  /// fact group alone (a list sort, the naming level) stamps only its own
  /// clock and leaves them for a later one.
  static AppSettings _withResolvedOrder(AppSettings settings) {
    final resolved = resolveDiveDetailOrder(
      settings.diveDetailSections,
      flag: settings.diveDetailOrderCustomised,
    );
    return settings.copyWith(
      diveDetailSections: resolved.sections,
      diveDetailOrderCustomised: resolved.customised,
    );
  }

  AppSettings _mapRowToAppSettings(DiverSetting row) {
    return AppSettings(
      depthUnit: _parseDepthUnit(row.depthUnit),
      temperatureUnit: _parseTemperatureUnit(row.temperatureUnit),
      pressureUnit: _parsePressureUnit(row.pressureUnit),
      volumeUnit: _parseVolumeUnit(row.volumeUnit),
      weightUnit: _parseWeightUnit(row.weightUnit),
      altitudeUnit: _parseAltitudeUnit(row.altitudeUnit),
      distanceUnit: _parseDistanceUnit(row.distanceUnit),
      gasConsumptionDisplay: GasConsumptionDisplay.fromName(
        row.gasConsumptionDisplay,
      ),
      gasModel: GasModel.fromName(row.gasModel),
      defaultPlannerWaterType:
          PlannerWaterType.values.asNameMap()[row.defaultPlannerWaterType] ??
          PlannerWaterType.salt,
      defaultCurrency: row.defaultCurrency,
      preferredCurrencyCodes: decodePreferredCurrencyCodes(
        row.preferredCurrencyCodes,
      ),
      visibilityScalePreset: _parseVisibilityScalePreset(
        row.visibilityScalePreset,
      ),
      visibilityScaleExcellentM: row.visibilityScaleExcellentM,
      visibilityScaleGoodM: row.visibilityScaleGoodM,
      visibilityScaleModerateM: row.visibilityScaleModerateM,
      visibilityScaleFreshPreset: _parseVisibilityScaleOverride(
        row.visibilityScaleFreshPreset,
      ),
      visibilityScaleFreshExcellentM: row.visibilityScaleFreshExcellentM,
      visibilityScaleFreshGoodM: row.visibilityScaleFreshGoodM,
      visibilityScaleFreshModerateM: row.visibilityScaleFreshModerateM,
      visibilityScaleBrackishPreset: _parseVisibilityScaleOverride(
        row.visibilityScaleBrackishPreset,
      ),
      visibilityScaleBrackishExcellentM: row.visibilityScaleBrackishExcellentM,
      visibilityScaleBrackishGoodM: row.visibilityScaleBrackishGoodM,
      visibilityScaleBrackishModerateM: row.visibilityScaleBrackishModerateM,
      coordinateFormat: _parseCoordinateFormat(row.coordinateFormat),
      seascapeAppearance: SeascapeAppearance.decode(row.seascapeAppearance),
      seascapeVerticalExaggerationOverrides: _decodeExaggerationOverrides(
        row.seascapeVerticalExaggerationOverrides,
      ),
      timeFormat: _parseTimeFormat(row.timeFormat),
      dateFormat: _parseDateFormat(row.dateFormat),
      firstDayOfWeek: _parseFirstDayOfWeek(row.firstDayOfWeek),
      themeMode: _parseThemeMode(row.themeMode),
      themePresetId: row.themePreset,
      accentNavIcons: row.accentNavIcons,
      accentSectionHeaders: row.accentSectionHeaders,
      accentListIcons: row.accentListIcons,
      locale: row.locale,
      placeNameLanguage: PlaceNameLanguage.normalize(row.placeNameLanguage),
      defaultDiveType: row.defaultDiveType,
      defaultTankVolume: row.defaultTankVolume,
      defaultStartPressure: row.defaultStartPressure,
      defaultTankPreset: row.defaultTankPreset,
      applyDefaultTankToImports: row.applyDefaultTankToImports,
      suggestRegulatorFromLastDive: row.suggestRegulatorFromLastDive,
      gfLow: row.gfLow,
      gfHigh: row.gfHigh,
      plannerBailoutGfEnabled: row.plannerBailoutGfEnabled,
      plannerBailoutGfLow: row.plannerBailoutGfLow,
      plannerBailoutGfHigh: row.plannerBailoutGfHigh,
      ppO2MaxWorking: row.ppO2MaxWorking,
      ppO2MaxDeco: row.ppO2MaxDeco,
      ppO2DecoBandsEnabled: row.ppO2DecoBandsEnabled,
      ppO2DecoBand1: row.ppO2DecoBand1,
      ppO2DecoBand2: row.ppO2DecoBand2,
      ppO2DecoBand3: row.ppO2DecoBand3,
      maxO2DepthEnabled: row.maxO2DepthEnabled,
      maxO2DepthMeters: row.maxO2DepthMeters,
      ccrSetpointLow: row.ccrSetpointLow,
      ccrSetpointHigh: row.ccrSetpointHigh,
      ccrSetpointSwitchDepth: row.ccrSetpointSwitchDepth,
      ccrAscentSetpointStages:
          SetpointStage.listFromJson(row.ccrAscentSetpointStages) ?? const [],
      ccrDiluentModPpO2: row.ccrDiluentModPpO2,
      cnsWarningThreshold: row.cnsWarningThreshold,
      ascentRateWarning: row.ascentRateWarning,
      ascentRateCritical: row.ascentRateCritical,
      showCeilingOnProfile: row.showCeilingOnProfile,
      showDecoStopsOnProfile: row.showDecoStopsOnProfile,
      safetyReviewEnabled: row.safetyReviewEnabled,
      safetyReviewDisabledRules: _decodeDisabledRules(
        row.safetyReviewDisabledRules,
      ),
      noFlyPreset: NoFlyPreset.fromDbValue(row.noFlyPreset),
      coldWaterThresholdC: row.coldWaterThresholdC,
      deepDiveThresholdM: row.deepDiveThresholdM,
      highO2ThresholdPercent: row.highO2ThresholdPercent,
      conditionEngineEnabled: row.conditionEngineEnabled,
      conditionDisabledRules: _decodeDisabledRules(row.conditionDisabledRules),
      insightsMutedObservationRules: _decodeDisabledRules(
        row.insightsMutedObservationRules,
      ),
      equipmentDefaultStatuses: decodeEquipmentDefaultStatuses(
        row.equipmentDefaultStatuses,
      ),
      hiddenChamberIds: _decodeDisabledRules(row.hiddenChamberIds),
      emergencyRegion: row.emergencyRegion,
      hiddenTankPresetIds: _decodeDisabledRules(row.hiddenTankPresetIds),
      hiddenBuiltInIds: decodeHiddenBuiltIns(row.hiddenBuiltInIds),
      showAscentRateColors: row.showAscentRateColors,
      showNdlOnProfile: row.showNdlOnProfile,
      lastStopDepth: row.lastStopDepth,
      decoStopIncrement: row.decoStopIncrement,
      ascentGasSet:
          row.ascentGasSet >= 0 && row.ascentGasSet < AscentGasSet.values.length
          ? AscentGasSet.values[row.ascentGasSet]
          : AscentGasSet.allCarried,
      o2Narcotic: row.o2Narcotic,
      endLimit: row.endLimit,
      icdWarningsEnabled: row.icdWarningsEnabled,
      defaultNdlSource: MetricDataSource.fromInt(row.defaultNdlSource),
      defaultDecoStopSource: MetricDataSource.fromInt(
        row.defaultDecoStopSource,
      ),
      defaultTtsSource: MetricDataSource.fromInt(row.defaultTtsSource),
      defaultCnsSource: MetricDataSource.fromInt(row.defaultCnsSource),
      defaultGtrSource: MetricDataSource.fromInt(row.defaultGtrSource),
      gtrReservePressure: row.gtrReservePressure,
      cnsCalculationMethod: CnsCalculationMethod.fromDbValue(
        row.cnsCalculationMethod,
      ),
      cardColorAttribute: CardColorAttribute.fromName(row.cardColorAttribute),
      diveListViewMode: ListViewMode.fromName(row.diveListViewMode),
      groupTripsInDiveList: row.groupTripsInDiveList,
      autoTagImports: row.autoTagImports,
      downloadsFollowComputerOwner: row.downloadsFollowComputerOwner,
      omitUnusedOcGases: row.omitUnusedOcGases,
      siteListViewMode: ListViewMode.fromName(row.siteListViewMode),
      tripListViewMode: ListViewMode.fromName(row.tripListViewMode),
      equipmentListViewMode: ListViewMode.fromName(row.equipmentListViewMode),
      buddyListViewMode: ListViewMode.fromName(row.buddyListViewMode),
      diveCenterListViewMode: ListViewMode.fromName(row.diveCenterListViewMode),
      certificationListViewMode: ListViewMode.fromName(
        row.certificationListViewMode,
      ),
      courseListViewMode: ListViewMode.fromName(row.courseListViewMode),
      // Null: the row has never held a value (v262); read the default.
      pscrRatio: row.pscrRatio ?? _defaults.pscrRatio,
      profileMetricsFollowViewport:
          row.profileMetricsFollowViewport ??
          _defaults.profileMetricsFollowViewport,
      profileZoomTimeOnly:
          row.profileZoomTimeOnly ?? _defaults.profileZoomTimeOnly,
      // Null: never chosen (v456); the species id feature reads the default.
      marineLifeNamingLevel: row.marineLifeNamingLevel,
      mapStyle: MapStyle.fromName(row.mapStyle),
      mapSeamarks: row.mapSeamarks,
      mapNoaaCharts: row.mapNoaaCharts,
      siteMatchSensitivity: SiteMatchSensitivity.fromName(
        row.siteMatchSensitivity,
      ),
      autoAssignSiteOnDownload: row.autoAssignSiteOnDownload,
      usePhoneLocationForSite: row.usePhoneLocationForSite,
      trimTankPressureAtSurfacing: row.trimTankPressureAtSurfacing,
      cardColorGradientPreset: row.cardColorGradientPreset,
      cardColorGradientStart: row.cardColorGradientStart,
      cardColorGradientEnd: row.cardColorGradientEnd,
      tissueColorScheme: TissueColorScheme.fromName(row.tissueColorScheme),
      tissueVizMode: TissueVizMode.fromName(row.tissueVizMode),
      showMapBackgroundOnDiveCards: row.showMapBackgroundOnDiveCards,
      showPhotoBackgroundOnDiveCards: row.showPhotoBackgroundOnDiveCards,
      cardPhotoOverlayDark: row.cardPhotoOverlayDark,
      cardPhotoOverlayLight: row.cardPhotoOverlayLight,
      showMapBackgroundOnSiteCards: row.showMapBackgroundOnSiteCards,
      showCountryFlags: row.showCountryFlags,
      showDiveCountryFlags: row.showDiveCountryFlags,
      showBuddyCountryFlags: row.showBuddyCountryFlags,
      showTripCountryFlags: row.showTripCountryFlags,
      showDiveCenterCountryFlags: row.showDiveCenterCountryFlags,
      autoTripCover: row.autoTripCover,
      showMaxDepthMarker: row.showMaxDepthMarker,
      pinProfileOnScroll: row.pinProfileOnScroll,
      showPressureThresholdMarkers: row.showPressureThresholdMarkers,
      defaultRightAxisMetric: _parseRightAxisMetric(row.defaultRightAxisMetric),
      defaultShowTemperature: row.defaultShowTemperature,
      defaultShowPressure: row.defaultShowPressure,
      defaultShowHeartRate: row.defaultShowHeartRate,
      defaultShowSac: row.defaultShowSac,
      defaultShowEvents: row.defaultShowEvents,
      defaultShowPpO2: row.defaultShowPpO2,
      defaultShowPpN2: row.defaultShowPpN2,
      defaultShowPpHe: row.defaultShowPpHe,
      defaultShowGasDensity: row.defaultShowGasDensity,
      defaultShowGf: row.defaultShowGf,
      defaultShowSurfaceGf: row.defaultShowSurfaceGf,
      defaultShowMeanDepth: row.defaultShowMeanDepth,
      defaultShowTts: row.defaultShowTts,
      defaultShowGtr: row.defaultShowGtr,
      defaultShowCns: row.defaultShowCns,
      defaultShowOtu: row.defaultShowOtu,
      defaultShowGasSwitchMarkers: row.defaultShowGasSwitchMarkers,
      defaultShowLateGasSwitches: row.defaultShowLateGasSwitches,
      defaultShowPhotoMarkers: row.defaultShowPhotoMarkers,
      defaultShowGasTimeline: row.defaultShowGasTimeline,
      defaultShowO2CellMv: row.defaultShowO2CellMv,
      defaultShowCounterdiffusion: row.defaultShowCounterdiffusion,
      defaultShowBuoyancy: row.defaultShowBuoyancy,
      defaultShowAveloBuoyancy: row.defaultShowAveloBuoyancy,
      defaultShowAveloGasRemaining: row.defaultShowAveloGasRemaining,
      defaultShowComputerRmv: row.defaultShowComputerRmv,
      defaultShowTrim: row.defaultShowTrim,
      defaultShowDecoZone: row.defaultShowDecoZone,
      favouriteDiveTypeIds: _decodeDisabledRules(row.favouriteDiveTypeIds),
      diveTypeOrder: decodeDiveTypeOrder(row.diveTypeOrder),
      diveRoleOrder: decodeDiveTypeOrder(row.diveRoleOrder),
      defaultShowEstimatedTankPressure: row.defaultShowEstimatedTankPressure,
      defaultShowAscentRateLine: row.defaultShowAscentRateLine,
      notificationsEnabled: row.notificationsEnabled,
      serviceReminderDays: _parseReminderDays(row.serviceReminderDays),
      tripServiceLeadDays: row.tripServiceLeadDays,
      trendGapThreshold: TrendGapThreshold.fromMonths(
        row.trendGapCollapseMonths,
      ),
      checklistRecheckPause: ChecklistRecheckPause.fromMinutes(
        row.checklistRecheckMinutes,
      ),
      profileMetricColors: profileMetricColorsFromRow(row),
      listArrangements: listArrangementsFromRow(row),
      reminderTime: _parseReminderTime(row.reminderTime),
      showDataSourceBadges: row.showDataSourceBadges,
      showDiveFigure: row.showDiveFigure,
      showModeledBuoyancy: row.showModeledBuoyancy,
      autoColorCorrection: row.autoColorCorrection,
      plannerDescentRate: row.plannerDescentRate,
      plannerAscentRate: row.plannerAscentRate,
      plannerIntermediateAscentRate: row.plannerIntermediateAscentRate,
      plannerShallowAscentRate: row.plannerShallowAscentRate,
      plannerFinalAscentRate: row.plannerFinalAscentRate,
      plannerGasSwitchStopSeconds: row.plannerGasSwitchStopSeconds,
      plannerSacBottom: row.plannerSacBottom,
      plannerSacDeco: row.plannerSacDeco,
      plannerSacStressedFactor: row.plannerSacStressedFactor,
      plannerBuddyFactor: row.plannerBuddyFactor,
      plannerHypercapniaEnabled: row.plannerHypercapniaEnabled,
      plannerHypercapniaFactor: row.plannerHypercapniaFactor,
      plannerHypercapniaMinutes: row.plannerHypercapniaMinutes,
      plannerProblemSolvingMinutes: row.plannerProblemSolvingMinutes,
      plannerBestMixEndMeters: row.plannerBestMixEndMeters,
      plannerDeviationDepthDelta: row.plannerDeviationDepthDelta,
      plannerDeviationTimeMinutes: row.plannerDeviationTimeMinutes,
      plannerBatteryReserveFraction: row.plannerBatteryReserveFraction,
      plannerWalkSpeedMps: row.plannerWalkSpeedMps,
      plannerScrInjectionRate: row.plannerScrInjectionRate,
      plannerScrVo2: row.plannerScrVo2,
      plannerPscrVo2: row.plannerPscrVo2,
      plannerTurnPressureRule: domain.TurnPressureRule.values
          .asNameMap()[row.plannerTurnPressureRule],
      plannerTurnPressureFraction: row.plannerTurnPressureFraction,
      plannerAirBreakO2Seconds: row.plannerAirBreakO2Seconds,
      plannerAirBreakBreakSeconds: row.plannerAirBreakBreakSeconds,
      plannerReservePressure: row.plannerReservePressure,
      plannerBailoutResidualPressure: row.plannerBailoutResidualPressure,
      plannerBailoutDemandMarginPercent: row.plannerBailoutDemandMarginPercent,
      showProfilePanelInTableView: row.showProfilePanelInTableView,
      showDetailsPaneDives: row.showDetailsPaneDives,
      showDetailsPaneSites: row.showDetailsPaneSites,
      showDetailsPaneBuddies: row.showDetailsPaneBuddies,
      showDetailsPaneTrips: row.showDetailsPaneTrips,
      showDetailsPaneEquipment: row.showDetailsPaneEquipment,
      showDetailsPaneDiveCenters: row.showDetailsPaneDiveCenters,
      showDetailsPaneCertifications: row.showDetailsPaneCertifications,
      showDetailsPaneCourses: row.showDetailsPaneCourses,
      diveDetailSections: DiveDetailSectionConfig.sectionsFromJson(
        row.diveDetailSections,
      ),
      diveDetailOrderCustomised: row.diveDetailOrderCustomised,
      diveDetailLayout: DiveDetailLayout.fromName(row.diveDetailLayout),
      siteDetailSections: SiteDetailSectionConfig.sectionsFromJson(
        row.siteDetailSections,
      ),
      siteDetailLayout: DiveDetailLayout.fromName(row.siteDetailLayout),
      equipmentDetailSections: EquipmentDetailSectionConfig.sectionsFromJson(
        row.equipmentDetailSections,
      ),
      hasAcceptedPlanningDisclaimer: row.hasAcceptedPlanningDisclaimer,
    );
  }

  DepthUnit _parseDepthUnit(String value) {
    return DepthUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DepthUnit.meters,
    );
  }

  ProfileRightAxisMetric _parseRightAxisMetric(String value) {
    return ProfileRightAxisMetric.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ProfileRightAxisMetric.temperature,
    );
  }

  TemperatureUnit _parseTemperatureUnit(String value) {
    return TemperatureUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => TemperatureUnit.celsius,
    );
  }

  PressureUnit _parsePressureUnit(String value) {
    return PressureUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PressureUnit.bar,
    );
  }

  VolumeUnit _parseVolumeUnit(String value) {
    return VolumeUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => VolumeUnit.liters,
    );
  }

  WeightUnit _parseWeightUnit(String value) {
    return WeightUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => WeightUnit.kilograms,
    );
  }

  AltitudeUnit _parseAltitudeUnit(String value) {
    return AltitudeUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => AltitudeUnit.meters,
    );
  }

  DistanceUnit _parseDistanceUnit(String value) {
    return DistanceUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DistanceUnit.kilometers,
    );
  }

  /// Falls back to tropical, which reproduces the pre-v144 thresholds, so an
  /// unrecognized stored value degrades to the previous behaviour rather than
  /// throwing.
  VisibilityScalePreset _parseVisibilityScalePreset(String value) {
    return VisibilityScalePreset.values.firstWhere(
      (e) => e.name == value,
      orElse: () => VisibilityScalePreset.tropical,
    );
  }

  /// A fresh or brackish preset (issue #5212). Null, and a value this build
  /// does not know, read as "Same as salt", so a corrupt or newer value
  /// degrades to the salt scale rather than throwing.
  VisibilityScalePreset? _parseVisibilityScaleOverride(String? value) =>
      value == null ? null : VisibilityScalePreset.values.asNameMap()[value];

  /// Falls back to decimal degrees, which is what the app rendered before
  /// v150, so an unrecognized stored value degrades to the previous
  /// behaviour rather than throwing.
  CoordinateFormat _parseCoordinateFormat(String value) {
    return CoordinateFormat.values.firstWhere(
      (e) => e.name == value,
      orElse: () => CoordinateFormat.decimalDegrees,
    );
  }

  TimeFormat _parseTimeFormat(String value) {
    return TimeFormat.values.firstWhere(
      (e) => e.name == value,
      orElse: () => TimeFormat.twelveHour,
    );
  }

  DateFormatPreference _parseDateFormat(String value) {
    return DateFormatPreference.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DateFormatPreference.mmmDYYYY,
    );
  }

  /// An unknown name, such as one a newer peer wrote, reads as automatic.
  FirstDayOfWeek _parseFirstDayOfWeek(String value) {
    return FirstDayOfWeek.values.firstWhere(
      (e) => e.name == value,
      orElse: () => FirstDayOfWeek.auto,
    );
  }

  ThemeMode _parseThemeMode(String value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static String _themeModeToString(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  /// Encodes the per-site vertical-exaggeration override map (issue #2141
  /// follow-up) as a plain JSON object of siteId -> factor.
  static String _encodeExaggerationOverrides(Map<String, double> overrides) =>
      jsonEncode(overrides);

  /// Defensive decode: a missing column, malformed JSON, or a non-numeric
  /// entry never blocks settings loading -- it just drops that entry (or
  /// the whole map) back to "fully automatic".
  Map<String, double> _decodeExaggerationOverrides(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const {};
    }
    if (decoded is! Map) return const {};
    return {
      for (final entry in decoded.entries)
        if (entry.key is String && entry.value is num)
          entry.key as String: (entry.value as num).toDouble(),
    };
  }

  List<int> _parseReminderDays(String json) {
    try {
      final trimmed = json.trim();
      if (!trimmed.startsWith('[') || !trimmed.endsWith(']')) {
        return const [7, 14, 30];
      }
      final inner = trimmed.substring(1, trimmed.length - 1);
      if (inner.isEmpty) return const [7, 14, 30];
      return inner.split(',').map((s) => int.parse(s.trim())).toList();
    } catch (_) {
      return const [7, 14, 30];
    }
  }

  TimeOfDay _parseReminderTime(String time) {
    try {
      final parts = time.split(':');
      return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    } catch (_) {
      return const TimeOfDay(hour: 9, minute: 0);
    }
  }

  static String _formatReminderDays(List<int> days) => '[${days.join(', ')}]';

  /// The diver's ascent setpoint stages as stored: null for none, so a
  /// diver who never set any keeps the column a pre-v670 peer leaves.
  static String? _ascentStagesColumn(List<SetpointStage> stages) =>
      stages.isEmpty ? null : SetpointStage.listToJson(stages);

  static String _formatReminderTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}

/// JSON-encodes the disabled safety rules set (sorted for deterministic
/// storage); null when empty so the column stays compact.
String? _encodeDisabledRules(Set<String> rules) {
  if (rules.isEmpty) return null;
  final sorted = rules.toList()..sort();
  return jsonEncode(sorted);
}

Set<String> _decodeDisabledRules(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    // Tolerate corrupted values (non-list JSON, non-string elements) from bad
    // prefs or a malformed sync payload: fall back to "no rules disabled"
    // rather than crashing settings load.
    if (decoded is! List) return const {};
    return decoded.whereType<String>().toSet();
  } on FormatException {
    return const {};
  }
}

/// JSON-encodes the preferred currencies in their order; null when they are
/// the built-in defaults, so a diver who never chose keeps following them.
@visibleForTesting
String? encodePreferredCurrencyCodes(List<String> codes) {
  if (listEquals(codes, kDefaultPreferredCurrencyCodes)) return null;
  return jsonEncode(codes);
}

/// The preferred currencies stored in [raw]: the built-in defaults for null
/// or a malformed value (a bad sync payload must not empty every picker), and
/// the normalised codes otherwise, an empty list included.
@visibleForTesting
List<String> decodePreferredCurrencyCodes(String? raw) {
  if (raw == null || raw.isEmpty) return kDefaultPreferredCurrencyCodes;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return kDefaultPreferredCurrencyCodes;
    final codes = normalizePreferredCurrencyCodes(decoded.whereType<String>());
    // Only a stored `[]` means "none"; a list whose every entry is invalid
    // is malformed.
    if (codes.isEmpty && decoded.isNotEmpty) {
      return kDefaultPreferredCurrencyCodes;
    }
    return List.unmodifiable(codes);
  } on FormatException {
    return kDefaultPreferredCurrencyCodes;
  }
}

/// JSON-encodes a diver's order of dive types (issue #5418) or of dive roles
/// (issue #5581); null when there is none, so a diver who never reordered
/// keeps the default order.
@visibleForTesting
String? encodeDiveTypeOrder(List<String>? ids) {
  if (ids == null || ids.isEmpty) return null;
  return jsonEncode(ids);
}

/// The order of dive types or dive roles stored in [raw]: null (the
/// default order) for null, empty, malformed or `[]`, otherwise the string
/// entries in order, each id at its first position. A bad sync payload
/// falls back to the default rather than an order nobody chose.
@visibleForTesting
List<String>? decodeDiveTypeOrder(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    final ids = <String>{...decoded.whereType<String>()};
    return ids.isEmpty ? null : List.unmodifiable(ids);
  } on FormatException {
    return null;
  }
}
