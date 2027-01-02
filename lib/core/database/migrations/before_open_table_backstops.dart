part of 'app_database_migrations.dart';

/// The table-creation backstops from v217 on, run in this order from
/// `_beforeOpen`. Split out of before_open.dart, which reached the 800-line
/// limit (issue #2502). Each one is idempotent, so a database that arrives by
/// restore or sync-adopt, or sits above a rung that a parallel branch shipped
/// later, still gains the tables.
extension TableBackstopsFromV217 on AppDatabase {
  Future<void> _tableBackstopsFromV217() async {
    // v217 backstop: site classification tables, seed and indexes
    // (parallel-branch version-collision self-heal; all idempotent).
    await _assertSiteClassificationSchema();

    // v219 backstop: the equipment tag junction and its index
    // (parallel-branch version-collision self-heal; all idempotent).
    await _assertEquipmentTagSchema();

    // v221 backstop: the rental gear notes table (parallel-branch
    // version-collision self-heal; createTable is idempotent).
    await _assertDiveCenterGearNotesSchema();

    // v232 backstop: the trip cylinder tables and the dive_tanks link
    // (parallel-branch version-collision self-heal; all idempotent).
    await _assertTripCylindersSchema();

    // v234 backstop: the equipment sharing tables and the share pair
    // index (parallel-branch version-collision self-heal; all
    // idempotent).
    await _assertEquipmentSharingSchema();

    // v235 backstop: connection_maps and idx_sightings_dive_id
    // (parallel-branch version-collision self-heal; idempotent).
    await _assertConnectionMapsSchema();

    // v236 backstop: re-assert the dive_scenarios table and its index. A
    // database that arrives by restore or sync-adopt never runs onUpgrade,
    // and one already past 236 skips the v236 rung.
    await _assertDiveScenariosSchema();

    // v238 backstop: re-assert the saved_queries table. A database that
    // arrives by restore or sync-adopt never runs onUpgrade, and one
    // already at 239 or later skips the v238 rung.
    await _assertSavedQueriesSchema();

    // v242 backstop: the equipment service cache (local, idempotent).
    await _assertEquipmentServiceStatusTable();
    // v416 backstop: its soonest-due-date column (issue #1713).
    await _assertServiceStatusSoonestColumn();

    // v245 backstop: the certifications buddy index (idempotent).
    await _assertCertificationsBuddyIndex();
    // v247 backstop: the Explore derived metrics (local, idempotent).
    await _assertDerivedMetricsTable();
    // v348 backstop: its gas-use window columns (local, idempotent).
    await _assertDerivedMetricsGasUseColumns();
    // v439 backstop: its temperature columns (local, idempotent).
    await _assertDerivedMetricsInWaterTempColumn();
    // v362 backstop: the computed deco verdicts (local, idempotent).
    await _assertDiveDecoStatusTable();
    // v364 backstop: what an equipment set carries besides gear (issue
    // #4525), same restore/sync-adopt reasoning.
    await _assertSetBundleTables();

    // v248 backstop: trip_equipment and its item index (idempotent).
    await _assertTripEquipmentSchema();

    // v312 backstop: dive_tanks.extra_regulator_ids (idempotent; #3375).
    await _assertTankExtraRegulatorIds();

    // v690 backstop: dive_tanks.fill_card_id and fill_card_fills
    // (idempotent; #6093).
    await _assertFillCardLinkSchema();

    // v297 backstop: trip_checklist_sections, trip_checklist_items.section_id
    // and the category backfill+drop (idempotent; issue #3360).
    await _assertAndBackfillTripChecklistSections();

    // v298 backstop: checklist_template_sections,
    // checklist_template_items.section_id and the category backfill+drop
    // (idempotent; issue #3360).
    await _assertAndBackfillChecklistTemplateSections();

    // v299 backstop: pre_dive_checklist_template_sections,
    // pre_dive_checklist_template_items.section_id and the section
    // backfill+drop (idempotent; issue #3360). NOT called here: unlike the
    // other three table groups, pre_dive_checklist_templates/items can be
    // recreated from scratch later in this same beforeOpen by
    // _assertPreDiveChecklistSchema's parallel-branch self-heal (v128),
    // using the current table definitions -- which already bake in
    // section_id's foreign key. Running this backstop here, before that
    // self-heal, would see no templates table yet, skip, and leave that
    // self-heal to create the FK column with no sections table for it to
    // reference. Called from before_open.dart instead, right after that
    // self-heal and before _seedBuiltInPreDiveTemplates.

    // v300 backstop: pre_dive_session_sections,
    // pre_dive_session_items.section_id and the section backfill+drop
    // (idempotent; issue #3360).
    await _assertAndBackfillPreDiveSessionSections();

    // v250 backstop: trip_hides and site_hides (idempotent).
    await _assertTripHidesSchema();
    await _assertSiteHidesSchema();

    // v311 backstop: trip_shares and site_shares (idempotent).
    await _assertTripSharesSchema();
    await _assertSiteSharesSchema();

    // v265 backstop: Insights observation dismissals and muted rules.
    await _assertInsightObservationsSchema();

    // v267 backstop: the custom certification tables (parallel-branch
    // version-collision self-heal; idempotent).
    await _assertCustomCertificationSchema();

    // v268 backstop: the equipment location tables (parallel-branch
    // version-collision self-heal; idempotent).
    await _assertEquipmentLocationSchema();

    // v277 backstop: the documents tables (parallel-branch version-collision
    // self-heal; idempotent, schema only, never data).
    await _assertDocumentsSchema();

    // v279 backstop: dive_computer_connections (parallel-branch
    // version-collision self-heal; idempotent).
    await _assertDiveComputerConnectionSchema();

    // v289 backstop: shared library tables and columns (parallel-branch
    // version-collision self-heal, and the columns added to v289 before it
    // shipped; idempotent).
    await _assertSharedLibrarySchema();

    // v301 backstop: the logbook rules tables and indexes (parallel-branch
    // version-collision self-heal; idempotent).
    await _assertRuleSchema();

    // v309 backstop: the media and document tag junctions and their indexes
    // (parallel-branch version-collision self-heal; all idempotent).
    // _beforeOpen asserts the scope columns earlier.
    await _assertMediaAndDocumentTagSchema();

    // v320 backstop: nearby peers and the relay floor (local, idempotent).
    await _assertNearbySchema();

    // v401 backstop: media held back from older devices (issue #5122;
    // local, idempotent).
    await _assertHeldMediaSchema();

    // v465 backstop: what launch remembers about the last full check
    // (issue #6053; local, idempotent).
    await _assertOpenCheckSchema();

    // v326 backstop: the media_people table and its indexes (idempotent).
    await _assertMediaPeopleSchema();

    // v462 backstop: found divers not to be asked about (synced,
    // idempotent, issue #5887).
    await _assertMediaDiverDismissalVideoPosition();

    // v620 backstop: named dive profile chart presets (synced, idempotent,
    // issue #5504).
    await _assertChartPresetSchema();

    // v880 backstop: saved views of the Insights map (synced, idempotent,
    // issue #6431).
    await _assertInsightsMapViewSchema();

    // v336 backstop: trip_checklists and the checklist_id backfill+drop of
    // trip_id on trip_checklist_sections/trip_checklist_items (idempotent;
    // issue #3356).
    await _assertAndBackfillTripChecklists();

    // v341 backstop: the dive_plan_series table (issue #3565; idempotent).
    await _assertDivePlanSeriesTable();

    // v354 backstop: the dive_health_records table (issue #637; idempotent).
    await _assertDiveHealthRecordsTable();

    // v791 backstop: active-energy candidates and HealthKit export receipts.
    await _assertDiveEnergyTables();

    // v345 backstop: twin set pairings and their two columns (issue #4242;
    // idempotent).
    await _assertTwinSetSchema();

    // v352 backstop: media.observation_id and equipment.cover_media_id
    // (issue #3355; idempotent).
    await _assertEquipmentPhotoColumns();

    // v397 backstop: who sold a gear item (issue #5140; idempotent).
    await _assertEquipmentSellerColumns();

    // v780 backstop: what a gear item sold for and to whom (issue #6254;
    // idempotent).
    await _assertEquipmentSaleColumns();

    // v375 backstop: the marine life identification tables (issue #4678;
    // local, idempotent).
    await _assertMediaIdentificationTables();

    // v376 backstop: the identification tables' video columns (issue
    // #4675; local, idempotent). After the tables exist.
    await _assertIdentificationVideoColumns();

    // v377 backstop: the stretches of a video already scanned (issue
    // #4709; local, idempotent).
    await _assertIdentificationScannedRanges();

    // v378 backstop: the marks on a species tag the app applied (issue
    // #4727; synced columns, idempotent).
    await _assertMediaSpeciesAppTagColumns();

    // v381 backstop: what syncing marine life results needs (issue #4876;
    // synced, idempotent). After the v375 to v377 backstops.
    await _assertIdentificationSyncSchema();

    // v383 backstop: species covers and practice (issue #5027; synced,
    // idempotent).
    await _assertSpeciesRevampSchema();

    // v395 backstop: gear linked to photos and videos (issue #5046; synced,
    // idempotent).
    await _assertMediaEquipmentSchema();

    // v433 backstop: the owner link tables (issue #5272; synced,
    // idempotent), then the fold of any owner a legacy column still holds:
    // a database that reached v434 on a build without the v433 rung skipped
    // it, and would otherwise open with every photo and document on no
    // record. A no-op once the columns are empty.
    await _assertOwnerLinkSchema();
    _repaired += DataRepairCounts(dives: await foldLegacyOwnerColumns(this));

    // v399 backstop: shared library documents (issue #4713; idempotent,
    // the rebuild is skipped once diver_id is nullable). After the v289
    // backstop, which creates the library tables.
    await _assertSharedDocumentSchema();

    // v409 backstop: a trip's site wish list (synced, idempotent).
    await _assertTripSiteWishesTable();

    // v520 backstop: the courses taken on a trip (synced, idempotent, issue
    // #5913).
    await _assertTripCoursesTable();

    // v422 backstop: the site type to dive type mapping (synced,
    // idempotent, issue #2026).
    await _assertSiteTypeDiveTypesTable();

    // v414 backstop: dive centre prices, trip cost lines, the dive cost and
    // prices-as-of columns, and the centre tag junction (synced,
    // idempotent). _beforeOpen asserts the tag scope columns earlier.
    await _assertDiveCenterPricesSchema();

    // v477 backstop: a cost line's dives and course (synced, idempotent,
    // issue #5959). After the v414 backstop, which makes trip_costs.
    await _assertTripCostDivesSchema();

    // v451 backstop: buddy groups, their members, buddy tags and the
    // Buddies list's grouping column (synced, idempotent, issue #5814).
    await _assertBuddyGroupSchema();

    // v442 backstop: nullable trip dates and checklist due offsets (issue
    // #5287; idempotent, the rebuild is skipped once both are nullable).
    await _assertUndatedTripsSchema();
  }
}
