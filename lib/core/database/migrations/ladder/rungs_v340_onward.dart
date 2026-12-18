part of '../app_database_migrations.dart';

/// The rungs that take a database to schema version 340 and above.
///
/// New rungs are appended here. When this file nears 800 lines, give
/// it a closed range like its neighbours and start the next one.
///
/// A rung that rewrites stored values in place (not one that only adds
/// columns or copies them) lists the column in `changeLogRewrittenColumns`,
/// so a revert will not put back a value from before the rewrite.
extension RungsFromV340 on AppDatabase {
  Future<void> _rungsFromV340(
    Migrator m,
    int from,
    Future<void> Function() reportProgress,
  ) async {
    // v340: a combined dive's water temperature, CNS at the end and OTU
    // describe the whole dive again rather than its first segment (issue
    // #4136). Data only, so the compatibility floor does not move.
    if (from < 340) await repairCombinedDiveSummaries(this);
    if (from < 340) await reportProgress();

    // v341: dive_plan_series, a saved repetitive dive series, and the
    // dive_plans / dive_plan_tanks columns that place a plan in one (issue
    // #3565). Table and columns only, no backfill: a plan with no series is
    // a one-dive series. Re-asserted in beforeOpen. Renumbered from 339 and
    // then 340, which upstream claimed first for issues #3361 and #4136.
    if (from < 341) {
      await _assertDivePlanSeriesTable();
      await _assertDivePlanSeriesColumns();
    }
    if (from < 341) await reportProgress();

    // v342: dive_plans.fixed_start, whether a planned dive's start was set by
    // the diver rather than following from its surface interval, and
    // dive_plans.setting_overrides, the setting groups a dive keeps its own
    // values for (issue #3565, phase 2). Defaulted, no backfill. Re-asserted
    // in beforeOpen.
    if (from < 342) await _assertDivePlanPhase2Columns();
    if (from < 342) await reportProgress();

    // v343: diver_settings.first_day_of_week, the day a week starts on
    // (issue #4232). Defaulted to 'auto', no backfill. Re-asserted in
    // beforeOpen.
    if (from < 343) await _assertFirstDayOfWeekColumn();
    if (from < 343) await reportProgress();

    // v344: nav_tracks.source_file, the original file a route was imported
    // from (issue #4231). A nullable column with no backfill: a route
    // imported before keeps none until it is updated from its file.
    // Re-asserted in beforeOpen.
    if (from < 344) await _assertNavTrackSourceFileColumn();
    if (from < 344) await reportProgress();

    // v345: cylinder_pairings, two cylinders linked as a twin set over a
    // range of days, cylinder_fills.filled_together_id and
    // dive_tanks.twin_passport_id (issue #4242). Table and nullable columns
    // only, no backfill. Re-asserted in beforeOpen.
    if (from < 345) await _assertTwinSetSchema();
    if (from < 345) await reportProgress();

    // v346: an item's last service date is its newest service record's
    // again where logging an older record had moved it back (issue #4201).
    // Data only, so the compatibility floor does not move. Numbered 346 so
    // an open PR that also claimed 343 can take 345.
    if (from < 346) await _repairLastServiceDates();
    if (from < 346) await reportProgress();

    // v347: diver_settings.show_photo_background_on_dive_cards and the
    // photo overlay opacity per theme. Columns only, defaulted; re-asserted
    // in beforeOpen.
    if (from < 347) await _assertDiveCardPhotoBackgroundColumn();
    if (from < 347) await reportProgress();

    // v348: dive_derived_metrics.gas_use_s and gas_use_avg_depth_m, the
    // underwater time and depth whole-dive SAC and RMV divide by, and where
    // surface breathing stretched them (issue #2930). Nullable columns on a
    // device-local cache, no backfill: the engine version bump makes the
    // sweep rebuild every row. Plus dive_tanks.surface_breathing_duration,
    // minutes the diver enters, synced and nullable. Re-asserted in
    // beforeOpen.
    if (from < 348) await _assertDerivedMetricsGasUseColumns();
    if (from < 348) await _assertTankSurfaceBreathingColumn();
    if (from < 348) await reportProgress();

    // v349: an empty dives.water_temp takes the temperature the dive's source
    // rows measured; a download kept it on the source row only (issue #4333).
    // Data only, so the compatibility floor does not move. It fills empty
    // columns and rewrites none, so changeLogRewrittenColumns needs no entry.
    // Numbered 349 so open PR #4327, which claimed 347, can take 348.
    if (from < 349) await fillDiveWaterTempsFromSources(this);
    if (from < 349) await reportProgress();

    // v350: sightings.abundance, whether a sighting was only seen, sorted
    // into a REEF group, or counted exactly (issue #4337). A nullable
    // column with no backfill: null means the count is exact, so every
    // existing sighting reads as before. Raises the sync floor (see
    // minimumCompatibleSchemaVersion). Re-asserted in beforeOpen. Numbered
    // 350: main holds 349 and open PR #4327 is to take 348.
    if (from < 350) await _assertSightingAbundanceColumn();
    if (from < 350) await reportProgress();

    // v351: diver_settings.equipment_collapsed_groups, the Equipment page's
    // folded group keys (issue #4184). Nullable, no backfill. Re-asserted in
    // beforeOpen.
    if (from < 351) await _assertEquipmentCollapsedGroupsColumn();
    if (from < 351) await reportProgress();

    // v352: media.observation_id, the check-in a gear photo backs up, and
    // equipment.cover_media_id, the photo that stands for an item (issue
    // #3355). Nullable columns, no backfill. Re-asserted in beforeOpen.
    // Numbered 352: main holds 350, 351 and 354, and left 352 for this.
    if (from < 352) await _assertEquipmentPhotoColumns();
    if (from < 352) await reportProgress();

    // v354: dives.is_draft, a dive marked at the site that waits for its
    // readings (issue #637). Defaulted, no backfill, so the compatibility
    // floor does not move. Numbered 354: main holds 351 and open work
    // claims 352 and 353.
    if (from < 354) await _assertDiveIsDraftColumn();
    // v354 too: dive_health_records, Apple Health readings per dive.
    if (from < 354) await _assertDiveHealthRecordsTable();
    if (from < 354) await reportProgress();

    // v356: a merge slot on every source row of a dive that has no primary
    // row and no slot yet, one per display strand, so a combine the v184
    // rung could not classify keeps a re-parse off its rows after a
    // consolidation gives it a primary row (issue #4367). Data only, so the
    // compatibility floor does not move. It fills empty slots and rewrites
    // none, so changeLogRewrittenColumns needs no entry. Numbered 356: main
    // holds 354 and open work claims 352, 353 and 355.
    if (from < 356) await stampCombinedDiveSourceSlots(this);
    if (from < 356) await reportProgress();

    // v357: dive_profile_series.is_edit, the synced mark that a series is
    // the diver's manual edit (issue #4386). Nullable, no backfill: a series
    // written before it stays unknown. Re-asserted in beforeOpen. Numbered
    // 357 because main holds 356; renumbered from 353, then 355.
    if (from < 357) await _assertProfileSeriesIsEditColumn();
    if (from < 357) await reportProgress();

    // v358: a dive's rating back on the 1 to 5 star scale where a UDDF
    // import stored the file's 1 to 10 value, or 0 for an unrated dive
    // (issue #4415). Data only, so the compatibility floor does not move.
    // It rewrites dives.rating, so changeLogRewrittenColumns lists it.
    if (from < 358) await _repairOutOfScaleDiveRatings();
    if (from < 358) await reportProgress();

    // v359: diver_settings.pin_profile_on_scroll, whether dive details pins
    // a profile strip (issue #4423). Column only, defaulted on; re-asserted
    // in beforeOpen.
    if (from < 359) await _assertPinProfileOnScrollColumn();
    if (from < 359) await reportProgress();

    // v360: diver_settings.show_country_flags, the switch for the flags
    // beside site locations and trips (issue #4426). Defaulted on, no
    // backfill, so the compatibility floor does not move. Re-asserted in
    // beforeOpen. Renumbered from 359, which main took for #4423.
    if (from < 360) await _assertShowCountryFlagsColumn();
    if (from < 360) await reportProgress();

    // v361: dive_sites.country_code, the site's ISO country code (issue
    // #4426), backfilled from the country text each site already holds where
    // that text names one country. Nullable and offline, so the floor does
    // not move. The column is re-asserted in beforeOpen; the backfill runs
    // here only. Renumbered from 360.
    if (from < 361) await _assertSiteCountryCodeColumn();
    if (from < 361) await _backfillSiteCountryCodes();
    if (from < 361) await reportProgress();

    // v362: dive_deco_status, the computed deco verdicts the query
    // language's deco field reads (issue #4461). Table-only rung, no
    // backfill: the app fills it on demand. Re-asserted in beforeOpen.
    if (from < 362) await _assertDiveDecoStatusTable();
    if (from < 362) await reportProgress();

    // v363: dive_sites.catalogue_id, the built-in catalogue record a site
    // was adopted from. Nullable and offline, with nothing to backfill, so
    // the floor does not move. The column is re-asserted in beforeOpen.
    // Renumbered from 362, which main took for #4461.
    if (from < 363) await _assertSiteCatalogueIdColumn();
    if (from < 363) await reportProgress();

    // v364: what an equipment set carries besides gear (included sets,
    // weight presets, cylinder configurations) and the body composition
    // columns of the weight prediction (issue #4525). Tables and nullable
    // columns only, no backfill: a set with none of the three and a diver
    // with no body data are the correct starting state. Re-asserted in
    // beforeOpen. Renumbered from 363, which main took for the site
    // catalogue id.
    if (from < 364) await _assertSetBundleTables();
    if (from < 364) await _assertBodyCompositionColumns();
    if (from < 364) await reportProgress();

    // v365: diver_settings.recent_equipment_colors, the custom colours the
    // diver picked for their gear (issue #4537). Nullable, no backfill.
    // Re-asserted in beforeOpen. Renumbered from 364, which main took for
    // #4525.
    if (from < 365) await _assertRecentEquipmentColorsColumn();
    if (from < 365) await reportProgress();

    // v366: diver_settings.default_show_counterdiffusion, the default
    // visibility of the isobaric counterdiffusion overlay on the dive profile
    // (issue #4530). Column only, defaulted off; re-asserted in beforeOpen.
    // Renumbered from 365, which main took for #4537.
    if (from < 366) await _assertDefaultShowCounterdiffusionColumn();
    if (from < 366) await reportProgress();

    // v367: dives.media_time_offset_seconds, the correction for a camera
    // whose clock disagrees with the dive computer's (issue #4539). Column
    // only, defaulted to 0, so the compatibility floor does not move.
    // Re-asserted in beforeOpen. Renumbered from 366, which main took for
    // #4530.
    if (from < 367) await _assertDiveMediaTimeOffsetColumn();
    if (from < 367) await reportProgress();

    // v368: equipment_attributes.value_unit, the unit an item's own number
    // reads in (issue #4534). Nullable, no backfill: every existing row
    // follows the diver's settings, as it did. Re-asserted in beforeOpen.
    // The same rung repairs cylinder volumes an imperial diver typed in
    // cubic feet, stored as water volume until now. Data only, so the floor
    // does not move; it rewrites equipment_attributes.value_num, so
    // changeLogRewrittenColumns lists it, and it repeats after each sync
    // apply for rows a peer below v368 still sends. Renumbered from 366 and
    // 367, which main took.
    if (from < 368) await _assertAttributeValueUnitColumn();
    if (from < 368) await _repairCylinderVolumeCubicFeet();
    if (from < 368) await reportProgress();

    // v369: dive_sites.catalogue_answers, what a diver has settled about
    // built-in catalogue records for a site, and the link and answers a
    // profile keeps for a shared library site in library_site_notes.
    // Nullable, with nothing to backfill, so the floor does not move. The
    // columns are re-asserted in beforeOpen. Renumbered three times: main took
    // 365 for #4537, 367 for #4539 and 368 for #4544.
    if (from < 369) await _assertSiteCatalogueAnswersColumns();
    if (from < 369) await reportProgress();

    // v370: diver_settings.default_show_buoyancy, the default visibility of
    // the net buoyancy line on the dive profile (issue #4593). Column only,
    // defaulted off; re-asserted in beforeOpen.
    if (from < 370) await _assertDefaultShowBuoyancyColumn();
    if (from < 370) await reportProgress();

    // v371: diver_settings.favourite_dive_type_ids, the dive types a diver
    // starred to list first in the pickers (issue #4413). Nullable, no
    // backfill, so the floor does not move; re-asserted in beforeOpen.
    if (from < 371) await _assertFavouriteDiveTypeIdsColumn();
    if (from < 371) await reportProgress();

    // v372: buddies.country and buddies.country_code, where a buddy is from
    // and the ISO code read from it (issue #4457). Nullable, nothing to
    // backfill, so the floor does not move. Re-asserted in beforeOpen.
    // Renumbered from 371, which main took for #4413.
    if (from < 372) await _assertBuddyCountryColumns();
    if (from < 372) await reportProgress();

    // v373: dive_centers.logo, a center's logo as a square JPEG (issue
    // #4460). Nullable, no backfill, so the floor does not move.
    // Re-asserted in beforeOpen. Renumbered twice: main took 371 for #4413
    // and 372 for #4457.
    if (from < 373) await _assertDiveCenterLogoColumn();
    if (from < 373) await reportProgress();

    // v374: a plan's own SCR injection rate, SCR VO2 and pSCR VO2
    // (dive_plans, nullable: null follows the diver) and the diver's
    // defaults for them (diver_settings, defaulted to the figures every plan
    // used before) (issue #4660). Columns only, no backfill, so the floor
    // does not move. Re-asserted in beforeOpen.
    if (from < 374) await _assertScrFlowColumns();
    if (from < 374) await reportProgress();

    // v375: media_identification_runs and media_identifications (issue
    // #4668). Table-only rung, nothing to backfill: the app fills them as
    // photos are analysed. Never synced. Re-asserted in beforeOpen.
    // Renumbered from 374, which main took for #4660.
    if (from < 375) await _assertMediaIdentificationTables();
    if (from < 375) await reportProgress();

    // v376: a video's scan progress and length on the run, and each
    // identification's time range, path, claim and label flags (issue
    // #4675). Columns only, no backfill.
    if (from < 376) await _assertIdentificationVideoColumns();
    if (from < 376) await reportProgress();

    // v377: the stretches of a video already scanned, on its run (issue
    // #4709). Column only, no backfill: a null reads as one stretch from 0
    // to scanned_ms.
    if (from < 377) await _assertIdentificationScannedRanges();
    if (from < 377) await reportProgress();

    // v378: the marks on a species tag the app applied (issue #4727):
    // unconfirmed, and whether it created its sighting or species. Columns
    // only, no backfill: null is the diver's own tag. The floor rises to
    // 378 (see minimumCompatibleSchemaVersion).
    if (from < 378) await _assertMediaSpeciesAppTagColumns();
    if (from < 378) await reportProgress();

    // v379: the default visibility and palette colour of the three Avelo
    // lines on the dive profile (issue #4664). Columns only, defaulted off
    // or null; re-asserted in beforeOpen. The floor does not move.
    if (from < 379) await _assertAveloLineColumns();
    if (from < 379) await reportProgress();

    // v380 (issue #4847): a lone download the v356 stamp took for a combined
    // dive gets its source back as primary with no slot, so a re-parse can
    // replace the profile again; and a live series duplicating its source's
    // own under another computer's label (left by the v182 pack) is demoted.
    // Data only, so the floor does not move. Both rewrite is_primary, which
    // is never null: declaring it in changeLogRewrittenColumns would refuse
    // restoring every source row and series deleted before v380, so it is
    // left out, and both repairs run again after each inbound sync apply.
    if (from < 380) await repairLoneDownloadSources(this);
    if (from < 380) await demoteDuplicatePrimarySeries(this);
    if (from < 380) await reportProgress();

    // v381 (issue #4876): marine life results sync. Clocks on both
    // identification tables, a run's origin, run id and naming bars, the
    // decision clock, and the crops table; each run gets a run id shared by
    // its rows. The floor rises to 381 (see minimumCompatibleSchemaVersion).
    if (from < 381) await _assertIdentificationSyncSchema();
    if (from < 381) await reportProgress();

    // v382 (issue #4909): dives.hand_set_fields, the computer-written values
    // the diver set by hand. Nullable with no backfill, so only edits saved
    // after the update are marked; re-asserted in beforeOpen. The floor does
    // not move.
    if (from < 382) await _assertDiveHandSetFieldsColumn();
    if (from < 382) await reportProgress();

    // v383 (issue #5027): species_covers and species_practice, a diver's
    // cover crop and ID practice boxes per species. Additive and re-asserted
    // in beforeOpen; the floor does not move.
    if (from < 383) await _assertSpeciesRevampSchema();
    if (from < 383) await reportProgress();

    // v384 (issue #4934): trip_checklist_items.equipment_id, the inventory
    // link whose pack state decides a gear item's tick. Nullable, no
    // backfill. The floor rises to 384 (see minimumCompatibleSchemaVersion).
    if (from < 384) await _assertTripChecklistEquipmentColumn();
    if (from < 384) await reportProgress();

    // v385 (issue #4945): trip_equipment.bag_equipment_id, the bag a packed
    // item rides in, and bag_hlc, that assignment's own clock. Nullable, no
    // backfill, re-asserted in beforeOpen; the floor does not move.
    if (from < 385) await _assertTripEquipmentBagColumn();
    if (from < 385) await reportProgress();

    // v386: the nullable conditions for derived course requirements. The
    // floor rises to 386 (see minimumCompatibleSchemaVersion).
    if (from < 386) await _assertCourseRequirementConditionColumns();
    if (from < 386) await reportProgress();

    // v387 (issue #3793): diver_settings.ccr_setpoint_switch_depth (default
    // 10 m) and dive_plans.setpoint_switch_off (default off). Columns only,
    // no backfill; re-asserted in beforeOpen. The floor does not move.
    if (from < 387) await _assertCcrSetpointSwitchColumns();
    if (from < 387) await reportProgress();

    // v388 (issue #5073): a dive site's address, phone, email, website and
    // opening hours. Nullable, no backfill, re-asserted in beforeOpen; the
    // floor does not move.
    if (from < 388) await _assertSiteContactHoursColumns();
    if (from < 388) await reportProgress();

    // v389 (issue #5069): diver_settings.profile_zoom_time_only, the profile
    // chart's Time only zoom choice. Nullable, no backfill, re-asserted in
    // beforeOpen; the floor does not move. Numbered 389 because open work
    // claims 388.
    if (from < 389) await _assertProfileZoomTimeOnlyColumn();
    if (from < 389) await reportProgress();

    // v393 (issue #5110): the built-in BCD/wing inspection applies to wings.
    // A one-time UPDATE of one built-in row; not in the backstop, as the
    // v239 built-in backfill is not. The floor does not move.
    if (from < 393) await _backfillWingInspectionServiceKind();
    if (from < 393) await reportProgress();

    // v394 (issue #800): tank_presets.rated_capacity_cuft, the rated capacity
    // a copy of a built-in preset keeps. Nullable, no backfill, re-asserted
    // in beforeOpen; the floor does not move.
    if (from < 394) await _assertTankPresetRatedCapacityColumn();
    if (from < 394) await reportProgress();

    // v395 (issue #5046): media_equipment, gear items linked to photos and
    // videos. A new synced table, re-asserted in beforeOpen; the floor does
    // not move.
    if (from < 395) await _assertMediaEquipmentSchema();
    if (from < 395) await reportProgress();

    // v396 (issue #5001): a country flags switch for dives, buddies and
    // trips, each seeded from show_country_flags, which now covers sites
    // only. The copy runs here and never in beforeOpen, which would undo a
    // switch changed later. The floor does not move.
    if (from < 396) await _seedCountryFlagSwitches();
    if (from < 396) await reportProgress();

    // v397 (issue #5140): equipment.seller_buddy_id and
    // seller_dive_center_id, who sold a gear item. Nullable, no backfill,
    // re-asserted in beforeOpen; the floor does not move. Numbered 397
    // because open work claims 395.
    if (from < 397) await _assertEquipmentSellerColumns();
    if (from < 397) await reportProgress();

    // v398 (issue #5040): a dive reads its site's altitude and water type
    // rather than a copy, so the copies linking a site made (a value equal
    // to the site's) are cleared, and an empty entry or exit method is
    // filled from a site that lists exactly one, as linking it does. The
    // floor rises to 398 (see minimumCompatibleSchemaVersion). Neither
    // column joins changeLogRewrittenColumns (see
    // site_derived_dive_values.dart). The clear runs again after each
    // inbound sync apply; the fill runs here only. Numbered 398 because
    // main and open work hold 388 to 397.
    if (from < 398) await clearSiteCopiedDiveValues(this);
    if (from < 398) await fillDiveEntryExitFromSites(this);
    if (from < 398) await reportProgress();

    // v399 (issue #4713): documents shared through a shared site library.
    // documents.diver_id becomes nullable by a table rebuild, plus
    // documents.shared_library_id, document_pages.library_file_id and
    // shared_document_states; re-asserted in beforeOpen. The floor does not
    // move. Numbered 399 because main and open work hold 388 to 398.
    if (from < 399) await _assertSharedDocumentSchema();
    if (from < 399) await reportProgress();

    // v400 (issue #5104): service_records.firmware_version, the version a
    // firmware update installed. Column only, no backfill; re-asserted in
    // beforeOpen. The floor does not move. Numbered 400 because main and
    // open work hold 388 to 399.
    if (from < 400) await _assertFirmwareRecordColumn();
    if (from < 400) await reportProgress();

    // v401 (issue #5122): the device-local held_media table, the media this
    // device keeps back from older devices. Never synced; the floor does not
    // move. Re-asserted in beforeOpen.
    if (from < 401) await _assertHeldMediaSchema();
    if (from < 401) await reportProgress();

    // v402 (issue #5092): sightings.seen_at_seconds, when in the dive the
    // diver saw the species. Nullable, no backfill, re-asserted in
    // beforeOpen. The floor rises to 402 (see minimumCompatibleSchemaVersion).
    if (from < 402) await _assertSightingSeenAtColumn();
    if (from < 402) await reportProgress();

    // v403: diver_settings.preferred_currency_codes, the currencies a diver
    // lists first in the currency pickers (issue #4997). Nullable, no
    // backfill, so the floor does not move; re-asserted in beforeOpen.
    // Numbered 403 because main and open work hold 388 to 402.
    if (from < 403) await _assertPreferredCurrencyCodesColumn();
    if (from < 403) await reportProgress();

    // v404: divers.emergency_tag_share, the diver's emergency tag choices
    // as JSON (issue #5060). Nullable, no backfill, so the floor does not
    // move. Re-asserted in beforeOpen.
    if (from < 404) await _assertEmergencyTagColumn();
    if (from < 404) await reportProgress();

    // v405: equipment.catalogue_id and equipment.catalogue_answers, an
    // item's link to its equipment catalogue record and what the diver
    // settled about catalogue records for it (issue #5118). Nullable, with
    // nothing to backfill, so the floor does not move. Re-asserted in
    // beforeOpen.
    if (from < 405) await _assertEquipmentCatalogueColumns();
    if (from < 405) await reportProgress();

    // v406: the default visibility and palette colour of the trim line on
    // the dive profile (issue #5098). Columns only, defaulted off or null;
    // re-asserted in beforeOpen. The floor does not move.
    if (from < 406) await _assertTrimLineColumns();
    if (from < 406) await reportProgress();

    // v407 (issue #5028): dive_weights.side and weight_preset_entries.side,
    // the side a weight is carried on, for the trim figure's roll. Nullable
    // with no backfill, null meaning both sides; re-asserted in beforeOpen.
    // The floor does not move.
    if (from < 407) await _assertWeightSideColumns();
    if (from < 407) await reportProgress();

    // v408 (issue #4975): diver_settings.equipment_detail_sections, the gear
    // item page's card order and visibility. Nullable column, no backfill;
    // re-asserted in beforeOpen. The floor does not move.
    if (from < 408) await _assertEquipmentDetailSectionsColumn();
    if (from < 408) await reportProgress();

    // v409: trip_site_wishes, the dive sites a diver wants to dive on a
    // trip. A new synced table, re-asserted in beforeOpen; the floor does
    // not move.
    if (from < 409) await _assertTripSiteWishesTable();
    if (from < 409) await reportProgress();

    // v410: the default visibility and palette colour of the deco zone line
    // on the dive profile (issue #5275). Columns only, defaulted off or null;
    // re-asserted in beforeOpen. The floor does not move.
    if (from < 410) await _assertDecoZoneColumns();
    if (from < 410) await reportProgress();

    // v411 (issue #5240): dive_plans.summary_printed_runtime_minutes, the
    // runtime a plan's own table prints. Nullable, no backfill: the lists
    // round the total until the plan is next saved. Re-asserted in
    // beforeOpen. The floor rises to 411 (see minimumCompatibleSchemaVersion).
    if (from < 411) await _assertPlanPrintedRuntimeColumn();
    if (from < 411) await reportProgress();

    // v412 (issue #5323): cylinder_config_items.transmitter_equipment_id,
    // the Transmitter gear item on a saved cylinder. Nullable, no backfill; re-asserted in
    // beforeOpen. The floor does not move.
    if (from < 412) await _assertCylinderConfigItemTransmitterColumn();
    if (from < 412) await reportProgress();

    // v413 (issue #5333): diver_settings.show_dive_center_country_flags,
    // seeded from show_country_flags (the sites switch). Re-asserted in
    // beforeOpen without the copy. The floor does not move.
    if (from < 413) await _seedDiveCenterCountryFlags();
    if (from < 413) await reportProgress();

    // v414 (issue #5286): dive centre prices, trip cost lines, a dive's own
    // cost, a centre's prices-as-of date and centre tags. New synced tables
    // and nullable or defaulted columns, re-asserted in beforeOpen. The
    // floor does not move.
    if (from < 414) await _assertDiveCenterPricesSchema();
    if (from < 414) await reportProgress();

    // v415: the seamarks and NOAA chart switches of every map's layers menu
    // (issue #5356). Columns only, defaulted off; re-asserted in beforeOpen.
    // The floor does not move. Numbered 415: main holds 413 and 414, and
    // open work (#5326) claims 412.
    if (from < 415) await _assertMapOverlayColumns();
    if (from < 415) await reportProgress();

    // v416 (issue #1713): equipment_service_status.soonest_due_date, the
    // earliest dated clock the "due within N days" filter reads. A local
    // cache column, nullable, no backfill: the engine rewrites the cache.
    // Re-asserted in beforeOpen. The floor does not move.
    if (from < 416) await _assertServiceStatusSoonestColumn();
    if (from < 416) await reportProgress();

    // v417: media.dive_center_id, a dive center's own photos (issue #1744).
    // Nullable column and index, re-asserted in beforeOpen. The floor does
    // not move; older builds hold center-only rows out of their sweep
    // through the held-media export (held_media_export.dart). Numbered 417:
    // main holds 416.
    if (from < 417) await _assertMediaDiveCenterIdColumn();
    if (from < 417) await reportProgress();

    // v418: dive_tanks.hand_set_fields (issue #5057), the cylinder values
    // the diver set by hand, so a re-parse keeps them. Nullable, no
    // backfill, re-asserted in beforeOpen; the floor does not move.
    if (from < 418) await _assertTankHandSetFieldsColumn();
    if (from < 418) await reportProgress();

    // v419 (issue #5325): a source whose duration still holds the bottom
    // time an importer stored before #2448 gets the runtime its own entry
    // and exit say it recorded. The lone-download repair runs again after
    // it, for a dive the short duration made look combined. Data only, so
    // the floor does not move; the column is left out of
    // changeLogRewrittenColumns (see repairSourceBottomTimeDurations), and
    // both repairs run again after each inbound sync apply. Numbered 419:
    // open work (#5403, #5417) claims 418.
    if (from < 419) await repairSourceBottomTimeDurations(this);
    if (from < 419) await repairLoneDownloadSources(this);
    if (from < 419) await reportProgress();

    // v420 (issue #5418): diver_settings.dive_type_order, each diver's own
    // order of dive types. Nullable column, no backfill; re-asserted in
    // beforeOpen. The floor does not move.
    if (from < 420) await _assertDiveTypeOrderColumn();
    if (from < 420) await reportProgress();

    // v421 (issue #1746): media.trip_id, a photo's home on a trip. Nullable,
    // no backfill; re-asserted in beforeOpen. The floor does not move.
    // Numbered 421: main holds 418 to 420.
    if (from < 421) await _assertMediaTripIdColumn();
    if (from < 421) await reportProgress();

    // v422 (issue #2026): site_type_dive_types, the diver's edits to which
    // dive types a site type adds, and dive_sites.dive_type_ids, a site's
    // own list. A new synced table and a nullable column, no backfill, so
    // the floor does not move. Both re-asserted in beforeOpen. Numbered
    // 422: main holds 421.
    if (from < 422) await _assertSiteTypeDiveTypesTable();
    if (from < 422) await _assertSiteDiveTypeIdsColumn();
    if (from < 422) await reportProgress();

    // v423 (issue #2023): cover_media_id on dive_sites, dives and trips, the
    // photo a diver chose to stand for the record. Nullable, no backfill,
    // re-asserted in beforeOpen. The floor does not move. Numbered 423: main
    // holds 422.
    if (from < 423) await _assertCoverMediaColumns();
    if (from < 423) await reportProgress();

    // v424 (issue #5212): diver_settings gains a fresh and a brackish
    // visibility scale. Nullable columns, no backfill (null is "Same as
    // salt"); re-asserted in beforeOpen. The floor does not move. Numbered
    // 424: main holds 423.
    if (from < 424) await _assertVisibilityScaleWaterTypeColumns();
    if (from < 424) await reportProgress();

    // v425 (issue #5197): dives.swell_min_meters / swell_max_meters, a swell
    // band picked instead of a height. Nullable, no backfill; re-asserted in
    // beforeOpen. The floor does not move. Numbered 425: main holds 424.
    if (from < 425) await _assertSwellRangeColumns();
    if (from < 425) await reportProgress();

    // v426 (issue #5484): a dive computer's sidemount stand-in setting, three
    // dive_computers columns defaulting to off. Additive, no backfill;
    // re-asserted in beforeOpen. The floor does not move. Numbered 426: main
    // holds 422 to 425.
    if (from < 426) await _assertDiveComputerStandInColumns();
    if (from < 426) await reportProgress();

    // v427 (issue #5499): dive_plan_tanks.diluent_also_bailout, a plan's
    // diluent cylinder that is also the bailout, defaulting to off. Additive,
    // no backfill; re-asserted in beforeOpen. The floor does not move.
    // Numbered 427: main holds 426.
    if (from < 427) await _assertDiluentAlsoBailoutColumn();
    if (from < 427) await reportProgress();

    // v428 (issue #3533): dive_plans.annotations_json, notes pinned to points
    // of a plan's profile. Additive and nullable, no backfill; re-asserted in
    // beforeOpen. The floor does not move. Numbered 428: main holds 426.
    if (from < 428) await _assertPlanAnnotationsColumn();
    if (from < 428) await reportProgress();

    // v429 (issue #5510): saved searches the Refine sheet's old gas chips
    // made, an O2 range on any cylinder, become the dive's gas class
    // (`gas = nitrox`), each as an edit the next sync publishes (its hlc
    // cleared for backfillMissingHlc), so no device rewrites what it
    // receives. Data only, so the floor does not move;
    // saved_queries.query_json is in changeLogRewrittenColumns. Numbered 429:
    // open work (#5419, #5366, #5506) claims 427 and 428.
    if (from < 429) await _rewriteLegacyGasChipSavedQueries();
    if (from < 429) await reportProgress();

    // v430 (issue #5353): a cylinder name that is only the label of the
    // transmitter feeding it, which a download or "Apply to dives" filed
    // there until now, is cleared: a label names the transmitter, not the
    // cylinder. Data only, so the floor does not move; the column is left
    // out of changeLogRewrittenColumns (see clearTransmitterLabelTankNames),
    // and the clear runs again after each inbound sync apply and on a
    // reverted cylinder. Numbered 430: main holds 429, and open work
    // (#5419, #5506) claims 427 and 428.
    // Only this device's own rows: the upgrade cannot tell a newer peer's
    // name from an older peer's filed label, so those wait for the first
    // sync, which knows each peer's build.
    if (from < 430) {
      await clearTransmitterLabelTankNames(this, ownRowsOnly: true);
    }
    if (from < 430) await reportProgress();

    // v432 (issue #5520): dives.removed_cylinders, the cylinders the diver
    // removed, so a resync or re-parse does not add them back. Nullable, no
    // backfill; re-asserted in beforeOpen. The floor does not move.
    // Numbered 432: open work (#5419, #5536) claims 431.
    if (from < 432) await _assertDiveRemovedCylindersColumn();
    if (from < 432) await reportProgress();

    // v433 (issue #5272): a photo, video or document can belong to many
    // records. Every single owner column moves into media_owner_links or
    // document_owner_links (ids derived from the link, tombstoned links
    // skipped, new links unstamped for the HLC backfill) and is cleared.
    // The same fold runs after every inbound sync apply for peers below
    // v433. The floor rises to 433. Numbered 433: open work claimed 430 to
    // 432; main left 433 for it.
    if (from < 433) await _moveOwnersIntoLinks();
    if (from < 433) await reportProgress();

    // v434 (issue #5569): diver_settings.suggest_regulator_from_last_dive,
    // whether choosing a cylinder size fills in the regulator last used with
    // it. Defaulted on, no backfill; re-asserted in beforeOpen. The floor
    // does not move. Numbered 434: open work claims 431 (#5419, #5536) and
    // 433 (#5570).
    if (from < 434) await _assertRegulatorSuggestionColumn();
    if (from < 434) await reportProgress();

    // v436 (issue #5582): a switch that only declares the gas a dive starts
    // on, which a file import and a resync stored at the first sample (a
    // Subsurface gaschange, another program's first-waypoint switchmix), is
    // removed where every switch in the start window names the cylinder the
    // dive starts on without them, on dives whose switches the diver has not
    // edited. Every device removes the same rows, so nothing is tombstoned
    // or stamped; the removal runs again after each inbound sync apply for
    // peers below v436. Data only, so the floor does not move. Numbered
    // 436: open work claims 431 (#5419) and 435 (#5536).
    if (from < 436) await removeRedundantStartingGasSwitches(this);
    if (from < 436) await reportProgress();

    // v437: dives.exposure_protection (issue #5144). Column only, no
    // backfill; re-asserted in beforeOpen. The floor does not move.
    // Numbered 437: main holds 436 and open work (#5536) claims 435.
    if (from < 437) await _assertDiveExposureProtectionColumn();
    if (from < 437) await reportProgress();

    // v438 (issue #5601): certifications.is_archived, a card the diver keeps
    // as a record that no longer warns or counts. Defaulted off, no backfill;
    // re-asserted in beforeOpen. The floor does not move. Numbered 438: main
    // holds 437 and 439 and left 438 for this change.
    if (from < 438) await _assertCertificationArchiveColumn();
    if (from < 438) await reportProgress();

    // v439: dive_derived_metrics.in_water_temp_c, the water temperature a
    // dive was spent in, which the Warmest dive record ranks by (issue
    // #5579), and profile_min_temp_c, the profile's coldest reading, which
    // the Coldest dive record falls back to (issue #5663). Device-local, no backfill: the derived metrics engine bump
    // makes the sweep rebuild every row. Re-asserted in beforeOpen. The
    // floor does not move. Numbered 439: open work claims 437 (#5639) and
    // 438 (#5647).
    if (from < 439) await _assertDerivedMetricsInWaterTempColumn();
    if (from < 439) await reportProgress();

    // v440: a trip's own visibility scale (issue #5543), trips.visibility_scale
    // and three custom thresholds. Columns only, no backfill; re-asserted in
    // beforeOpen. The floor does not move. Numbered 440: main holds 439
    // and open work claims 438 (#5647).
    if (from < 440) await _assertTripVisibilityScaleColumns();
    if (from < 440) await reportProgress();

    // v441: dives.weather_conditions (issue #5578). Column only, no
    // backfill (dives whose stored forecast code says fog start with none);
    // re-asserted in beforeOpen. The floor does not move. Numbered 441:
    // main holds 440 and open work claims 438 (#5647).
    if (from < 441) await _assertDiveWeatherConditionsColumn();
    if (from < 441) await reportProgress();

    // v442: trips without dates (issue #5287). trips.start_date and
    // end_date lose NOT NULL (a rebuild), and trip_checklist_items gains
    // due_offset_days. Schema only, no backfill: every existing trip keeps
    // its dates. Raises the compatibility floor (see AppDatabase). Numbered
    // 442: main holds 441 (#5578) and open work (#5647) claims 438.
    if (from < 442) await _assertUndatedTripsSchema();
    if (from < 442) await reportProgress();

    // v443 (issue #5702): a logged dive whose entry time and start disagree
    // on the same day starts at its entry time. Filling a planned dive or a
    // draft from a download moved the entry time only, so the dive list kept
    // the planned guess. A dive with a source at an offset keeps its zero.
    // Every device makes the same rewrite, so nothing is stamped; it runs
    // again wherever a dive can come back in that shape (listed on
    // repairDiveStartTimes), and a revert repairs what it puts back rather
    // than the column joining changeLogRewrittenColumns. Data only, so the
    // floor does not move. Numbered 443: main holds 442 (#5677).
    if (from < 443) await repairDiveStartTimes(this);
    if (from < 443) await reportProgress();

    // v445 (issue #5754): notes a Diving Log import stored as the comment's
    // RTF source become its plain text (a dive's notes, a site's
    // description, and buddy, trip, equipment and dive centre notes). Each
    // is an edit the next sync publishes (its hlc cleared for
    // backfillMissingHlc), because a device below v445 can still import
    // RTF, so no device rewrites what it receives. The columns join
    // changeLogRewrittenColumns with changeLogValuesRewrittenBefore. Data
    // only, so the floor does not move. Numbered 445: open work (#5737,
    // #5738) claims 444.
    if (from < 445) await _repairRtfNotes();
    if (from < 445) await reportProgress();

    // v446 (issue #5534): dive_plans.overhead_json, the overhead (cave)
    // settings of an open-circuit plan. Additive and nullable, no backfill;
    // re-asserted in beforeOpen. The floor does not move. Renumbered from
    // 444, which main passed while this was open: a database at 445 never
    // runs a rung below it. Numbered 446: main holds 445 (#5754).
    if (from < 446) await _assertPlanOverheadColumn();
    if (from < 446) await reportProgress();

    // v447 (issue #5795): buddies.name_suffix, an optional label shown after
    // a buddy's name. Additive and nullable, no backfill; re-asserted in
    // beforeOpen. The floor does not move.
    if (from < 447) await _assertBuddyNameSuffixColumn();
    if (from < 447) await reportProgress();

    // v451 (issue #5814): buddy groups, their members, buddy tags,
    // tags.applies_to_buddies and diver_settings.buddy_list_group_by. New
    // tables and nullable or defaulted columns, re-asserted in beforeOpen.
    // The floor does not move. Numbered 451: main holds 447 (#5795), and
    // open #5738, #5846 and #5850 claim 448 to 450.
    if (from < 451) await _assertBuddyGroupSchema();
    if (from < 451) await reportProgress();

    // v452 (issue #5581): diver_settings.dive_role_order, each diver's own
    // order of dive roles. Nullable column, no backfill; re-asserted in
    // beforeOpen. The floor does not move. Renumbered from 437 and then 448
    // as main moved past them while this was open: a database past a rung
    // never runs it. Numbered 452: main holds 451 (#5814), and open #5738,
    // #5846 and #5850 claim 448 to 450.
    if (from < 452) await _assertDiveRoleOrderColumn();
    if (from < 452) await reportProgress();

    // v453 (issue #5851): service_records.service_time_minutes, the
    // wall-clock time of day a service was done, which hours and dives
    // clocks count usage from. Additive and nullable, no backfill;
    // re-asserted in beforeOpen. The floor does not move. Renumbered from
    // 452 when main took it (#5581): a database past a rung never runs it.
    if (from < 453) await _assertServiceTimeColumn();
    if (from < 453) await reportProgress();

    // v455: connected_accounts.provider_account_id, the provider's own id
    // for the account a row signed in to (a Dropbox account_id), so a
    // sign-in is checked by account rather than by email. Additive and
    // nullable, no backfill here (DropboxAccountIdBackfill records it while
    // a token works: after a completed sync, or at launch on a device with
    // no sync backend); re-asserted in beforeOpen through
    // _assertConnectedAccountsSchema. The floor does not move. Renumbered
    // from 450 and then 453 as main passed them (#5836, #5853): a database
    // past a rung never runs it. Numbered 455: open #5737 claims 454.
    if (from < 455) await _assertConnectedAccountsSchema();
    if (from < 455) await reportProgress();
  }
}
