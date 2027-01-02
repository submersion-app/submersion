part of 'app_database_migrations.dart';

/// Backstops for the newest diver_settings and dive_plans columns, split out
/// of before_open.dart to keep it under the migration file size limit.
extension BeforeOpenSettingsColumns on AppDatabase {
  /// Re-asserts what a database that arrived by restore or sync-adopt, or one
  /// a renumbered rung skipped, may lack. Each helper is idempotent.
  Future<void> _assertSettingsColumnsFromV307() async {
    // v307 backstop: diver_settings air-break/turn-pressure defaults and
    // dive_plans.air_breaks_explicitly_off.
    await _assertAirBreaksTurnPressureDefaultColumns();
    // v308 backstop: dive_plans reserve_pressure/gf_low/gf_high made
    // nullable, diver_settings.planner_reserve_pressure added.
    await _assertDivePlanReserveAndGfNullable();
    // v310 backstop: diver_settings.downloads_follow_computer_owner.
    await _assertDownloadOwnerColumn();
    // v315 backstop: diver_settings.omit_unused_oc_gases.
    await _assertOmitUnusedOcGasesColumn();
    // v319 backstop: diver_settings per-O2-band deco ppO2 limits and the
    // explicit MOD for 100% O2, plus the matching dive_plans overrides
    // (issue #3580).
    await _assertPpO2DecoBandColumns();

    // v321 backstop: dive_plans per-plan "explicitly off" flags for the
    // bands and the explicit-depth override (issue #3580).
    await _assertPpO2DecoBandsExplicitlyOffColumns();

    // v322 backstop: diver_settings hypercapnia-bailout toggle/factor/
    // duration, plus the matching dive_plans overrides (issue #3743).
    await _assertHypercapniaBailoutColumns();

    // v323 backstop: diver_settings list arrangement columns and clock.
    await _assertListArrangementColumns();

    // v341 backstop: dive_plans series placement columns and the
    // dive_plan_tanks carry-over columns (issue #3565).
    await _assertDivePlanSeriesColumns();

    // v342 backstop: dive_plans.fixed_start and setting_overrides (issue
    // #3565, phase 2).
    await _assertDivePlanPhase2Columns();

    // v343 backstop: diver_settings.first_day_of_week (issue #4232).
    await _assertFirstDayOfWeekColumn();
    // v347 backstop: diver_settings.show_photo_background_on_dive_cards.
    await _assertDiveCardPhotoBackgroundColumn();

    // v351 backstop: diver_settings.equipment_collapsed_groups (issue #4184).
    await _assertEquipmentCollapsedGroupsColumn();

    // v359 backstop: diver_settings.pin_profile_on_scroll (issue #4423).
    await _assertPinProfileOnScrollColumn();

    // v389 backstop: diver_settings.profile_zoom_time_only (issue #5069).
    await _assertProfileZoomTimeOnlyColumn();

    // v456 backstop: diver_settings.marine_life_naming_level (issue #5844).
    await _assertMarineLifeNamingLevelColumn();

    // v458 backstop: diver_settings.dive_detail_order_customised (issue
    // #5940).
    await _assertDiveDetailOrderCustomisedColumn();

    // v513 backstop: diver_settings.auto_trip_cover (issue #6062).
    await _assertAutoTripCoverColumn();

    // v360 backstop: diver_settings.show_country_flags (issue #4426).
    await _assertShowCountryFlagsColumn();

    // v365 backstop: diver_settings.recent_equipment_colors (issue #4537).
    await _assertRecentEquipmentColorsColumn();

    // v366 backstop: diver_settings.default_show_counterdiffusion (issue
    // #4530).
    await _assertDefaultShowCounterdiffusionColumn();

    // v370 backstop: diver_settings.default_show_buoyancy (issue #4593).
    await _assertDefaultShowBuoyancyColumn();

    // v379 backstop: the Avelo profile lines' visibility and colour columns
    // on diver_settings (issue #4664).
    await _assertAveloLineColumns();

    // v406 backstop: the trim line's visibility and colour columns on
    // diver_settings (issue #5098).
    await _assertTrimLineColumns();

    // v410 backstop: the deco zone line's visibility and colour columns on
    // diver_settings (issue #5275).
    await _assertDecoZoneColumns();

    // v415 backstop: the map overlay switches on diver_settings (issue
    // #5356).
    await _assertMapOverlayColumns();

    // v434 backstop: diver_settings.suggest_regulator_from_last_dive (issue
    // #5569).
    await _assertRegulatorSuggestionColumn();

    // v387 backstop: diver_settings.ccr_setpoint_switch_depth and
    // dive_plans.setpoint_switch_off (issue #3793).
    await _assertCcrSetpointSwitchColumns();

    // v670 backstop: diver_settings.ccr_ascent_setpoint_stages and
    // dive_plans.ascent_setpoint_stages (issue #5923).
    await _assertCcrAscentSetpointStageColumns();

    // v396 backstop: the Dives, Buddies and Trips country flag switches
    // (issue #5001). Columns only; the copy belongs to the rung.
    await _assertCountryFlagSwitchColumns();

    // v413 backstop: the Dive Centers country flag switch (issue #5333).
    // Column only; the copy belongs to the rung.
    await _assertDiveCenterCountryFlagsColumn();

    // v408 backstop: diver_settings.equipment_detail_sections (issue #4975).
    await _assertEquipmentDetailSectionsColumn();

    // v371 backstop: diver_settings.favourite_dive_type_ids (issue #4413).
    await _assertFavouriteDiveTypeIdsColumn();

    // v420 backstop: diver_settings.dive_type_order (issue #5418).
    await _assertDiveTypeOrderColumn();

    // v452 backstop: diver_settings.dive_role_order (issue #5581).
    await _assertDiveRoleOrderColumn();

    // v424 backstop: the fresh and brackish visibility scale columns on
    // diver_settings (issue #5212).
    await _assertVisibilityScaleWaterTypeColumns();

    // v403 backstop: diver_settings.preferred_currency_codes (issue #4997).
    await _assertPreferredCurrencyCodesColumn();

    // v374 backstop: the planner's SCR injection rate and VO2 columns on
    // dive_plans and diver_settings (issue #4660).
    await _assertScrFlowColumns();

    // v411 backstop: dive_plans.summary_printed_runtime_minutes (issue
    // #5240). Every saved plans read selects the whole row.
    await _assertPlanPrintedRuntimeColumn();

    // v480 backstop: diver_settings.checklist_recheck_minutes (issue #6075).
    await _assertChecklistRecheckMinutesColumn();
    // v700 backstop: diver_settings.auto_assign_site_on_download and
    // use_phone_location_for_site (issue #5967).
    await _assertAutoSiteAssignmentColumns();

    // v790 backstop: diver_settings.show_modeled_buoyancy (issue #6320).
    await _assertShowModeledBuoyancyColumn();
    // v833: shared calculation defaults.
    await _addColumnIfMissing('dive_plans', 'portable_engine_json', 'TEXT');
    await _addColumnIfMissing(
      'dive_plan_series',
      'starting_exposure_omitted',
      'INTEGER NOT NULL DEFAULT 0 CHECK (starting_exposure_omitted IN (0, 1))',
    );
    // v820 backstop: the bailout gradient factors on diver_settings and
    // dive_plans (issue #5924).
    await _assertBailoutGradientFactorColumns();
  }
}
