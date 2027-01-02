part of '../app_database_migrations.dart';

/// The rungs that take a database to schema version 454 and above.
///
/// New rungs are appended here. When this file nears 800 lines, give
/// it a closed range like its neighbours and start the next one.
///
/// A rung that rewrites stored values in place (not one that only adds
/// columns or copies them) lists the column in `changeLogRewrittenColumns`,
/// so a revert will not put back a value from before the rewrite.
extension RungsFromV454 on AppDatabase {
  Future<void> _rungsFromV454(
    Migrator m,
    int from,
    Future<void> Function() reportProgress,
  ) async {
    // v454 (issue #5734): certifications.credential_card_numbers, nullable,
    // re-asserted in beforeOpen. The floor does not move. A database a build
    // already took to 456 or 457 never runs it and gets the column from the
    // backstop.
    if (from < 454) await _assertCertificationCredentialCardNumbersColumn();
    if (from < 454) await reportProgress();

    // v456 (issue #5844): diver_settings.marine_life_naming_level, its own
    // sync clock and the mark of a level carried over from an old
    // preference. Nullable, no backfill (each device adopts its own pref on
    // load), re-asserted in beforeOpen. The floor does not move. Numbered
    // 456: main holds 453 (#5851), and open #5737 claims 454 and #5738 and
    // #5850 455.
    if (from < 456) await _assertMarineLifeNamingLevelColumn();
    if (from < 456) await reportProgress();

    // v457: connected_accounts.provider_account_id, the provider's own id
    // for the account a row signed in to (a Dropbox account_id), so a
    // sign-in is checked by account rather than by email. Additive and
    // nullable, no backfill here (DropboxAccountIdBackfill records it while
    // a token works: after a completed sync, or at launch on a device with
    // no sync backend); re-asserted in beforeOpen through
    // _assertConnectedAccountsSchema. The floor does not move. Renumbered
    // from 450, 453 and then 455 as main passed them (#5836, #5853, #5844):
    // a database past a rung never runs it. Numbered 457: open #5737 claims
    // 454 and #5738 455.
    if (from < 457) await _assertConnectedAccountsSchema();
    if (from < 457) await reportProgress();

    // v458 (issue #5940): diver_settings.dive_detail_order_customised,
    // whether the diver arranged the Dive Details cards. Not null, default
    // false, no backfill: a diver from before it is judged by whether the
    // saved order is a shipped default (dive_detail_section_defaults.dart).
    // Re-asserted in beforeOpen; the floor does not move. Numbered 458: main
    // holds 457, and open #5737 claims 454 and #5738 455.
    if (from < 458) await _assertDiveDetailOrderCustomisedColumn();
    if (from < 458) await reportProgress();

    // v459 (issue #5735): VDST's own course list. more_agencies_refresher
    // loses 'vdst', now covered by vdst_refresher, and the built-in
    // specialty currency rules gain VDST's rebreather, cavern and
    // decompression courses. Built-in rules' scopes; the floor does not
    // move. Renumbered from 455 and then 458 as main passed them (#5844,
    // #5850, #5940): a database past a rung never runs it.
    if (from < 459) await _applyVdstCourseListToCurrencyRules();
    if (from < 459) await reportProgress();

    // v460 (issue #5912): courses.cost and courses.cost_currency, what the
    // diver paid for a course. Nullable, no backfill, re-asserted in
    // beforeOpen. The floor does not move.
    if (from < 460) await _assertCourseCostColumns();
    if (from < 460) await reportProgress();

    // v462 (issue #5887): media_diver_dismissals, the found divers the
    // diver asked not to be asked about. A new synced table, re-asserted in
    // beforeOpen. The floor does not move. Renumbered from 458 and then 460
    // as main passed 458 and 459 (#5940, #5735): a database past a rung
    // never runs it. Numbered 462: open #5962 claims 460 and #5975 461.
    if (from < 462) await _assertMediaDiverDismissalSchema();
    if (from < 462) await reportProgress();

    // v465 (issue #6053): the device-local open_check table, what launch
    // remembers about the last full check. Never synced; re-asserted in
    // beforeOpen. The floor does not move. Numbered 465: open #6014, #6043,
    // #6045 and #6048 were still queued when main took this rung.
    if (from < 465) await _assertOpenCheckSchema();
    if (from < 465) await reportProgress();

    // v468 (issue #5887): media_diver_dismissals.video_position_ms, a
    // dismissed diver's moment in a video, re-asserted in beforeOpen. A
    // nullable column: the floor does not move. Numbered 468: open PRs
    // claim 463, 464, 466 and 467.
    if (from < 468) await _assertMediaDiverDismissalVideoPosition();
    if (from < 468) await reportProgress();

    // v477 (issue #5959): trip_costs.dives_each and course_id, and
    // trip_cost_dives, the dives that used a cost line. Nullable columns and
    // a new synced table, no backfill, re-asserted in beforeOpen. The floor
    // does not move. Renumbered from 467 as main passed it.
    if (from < 477) await _assertTripCostDivesSchema();
    if (from < 477) await reportProgress();

    // v480 (issue #6075): the diver's two answers at a checklist pause
    // re-check, pre_dive_session_items.reconfirmed_at and
    // recheck_failed_at, nullable with no backfill; and
    // diver_settings.checklist_recheck_minutes, not null, default 10.
    // Re-asserted in beforeOpen; the floor does not move. Renumbered
    // from 471 as main passed it.
    if (from < 480) await _assertSessionItemRecheckColumns();
    if (from < 480) await _assertChecklistRecheckMinutesColumn();
    if (from < 480) await reportProgress();

    // v491 (issue #6026): diver_settings.buddy_picker_sort, the order the
    // diver left the Select Buddies sheet in. Nullable, no backfill (null
    // reads as the sheet's starting order), re-asserted in beforeOpen with
    // the other list arrangement columns. The floor does not move.
    // Numbered 491: main is at 480, and open #6110 claims 492.
    if (from < 491) await _assertListArrangementColumns();
    if (from < 491) await reportProgress();

    // v500 (issue #6013): dive_centers.stamp_svg, a center's stamp as a
    // one-colour SVG. Nullable, no backfill, so the floor does not move.
    // Re-asserted in beforeOpen. Renumbered five times as main passed it,
    // last from 485 (#6065): a database past a rung never runs it. Numbered
    // 500: open pull requests claim 492 to 495, and others that main has
    // passed will take the next few.
    if (from < 500) await _assertDiveCenterStampColumn();
    if (from < 500) await reportProgress();

    // v513 (issue #6062): diver_settings.auto_trip_cover, whether a trip
    // with no chosen cover shows one of its own photos. Not null, default
    // true, re-asserted in beforeOpen; the floor does not move. Numbered
    // 513: main holds 500, and open PRs that main has passed will take the
    // next few.
    if (from < 513) await _assertAutoTripCoverColumn();
    if (from < 513) await reportProgress();

    // v520 (issue #5913): trip_courses, the courses a diver takes on a trip
    // and the days they run. A new synced table, re-asserted in beforeOpen.
    // The floor does not move. Renumbered from 493 as main passed it.
    if (from < 520) await _assertTripCoursesTable();
    if (from < 520) await reportProgress();

    // v533 (issue #5838): transmitters.on_rental_cylinders, whether the
    // diver moves a transmitter between rented cylinders. Not null, default
    // false, no backfill, re-asserted in beforeOpen. The floor does not
    // move. Renumbered from 475 and then 492 as main passed them: a
    // database past a rung never runs it.
    if (from < 533) await _assertTransmitterRentalCylindersColumn();
    if (from < 533) await reportProgress();

    // v540 (issue #5692): species.is_group, whether an entry stands for a
    // kind of animal rather than one species. Not null, default false, no
    // backfill, re-asserted in beforeOpen. The floor moves to 540: an older
    // reader would drop the flag and later publish it as false. Numbered
    // 540: main is at 533, and open PRs it has passed took lower numbers.
    if (from < 540) await _assertSpeciesGroupColumn();
    if (from < 540) await reportProgress();

    // v570 (issue #4667): dive_centers.opening_hours, when a center is open.
    // Nullable, no backfill, re-asserted in beforeOpen. The floor does not
    // move. Renumbered from 474 as main passed it.
    if (from < 570) await _assertDiveCenterOpeningHoursColumn();
    if (from < 570) await reportProgress();

    // v590 (issue #5661): dive_centers.affiliation_numbers, the number each
    // agency gives a center. Nullable, no backfill, re-asserted in
    // beforeOpen. The floor moves to 590: an older reader would drop the
    // numbers and later publish them as null. Renumbered from 550 when #6087
    // passed it.
    if (from < 590) await _assertAffiliationNumbersColumn();
    if (from < 590) await reportProgress();

    // v610 (issue #5728): course_instructors, everyone who taught a course.
    // A new synced table, seeded with each course's single instructor under
    // a deterministic id (courseInstructorLegacyId), so every device makes
    // the same row. The schema is re-asserted in beforeOpen; the seed runs
    // here only. The floor does not move. Renumbered from 476, 478, 540 and
    // then 580 as main passed them: a database past a rung never runs it.
    // Numbered 610: main holds 590, and an open PR claims 600.
    if (from < 610) {
      await _assertCourseInstructorSchema();
      await _seedCourseInstructorsFromLegacy();
    }
    if (from < 610) await reportProgress();

    // v620 (issue #5504): chart_presets, a diver's named dive profile chart
    // presets. A new synced table, re-asserted in beforeOpen. The floor
    // does not move. Renumbered from 477, 494, 560 and then 600 as main
    // passed them.
    if (from < 620) await _assertChartPresetSchema();
    if (from < 620) await reportProgress();

    // v640 (issue #5677): a course may be planned before its start date is
    // known. Existing dates are kept; the nullable column is re-asserted in
    // beforeOpen. The floor moves to 640: an older reader still requires the
    // date. Renumbered from 541 as main passed it.
    if (from < 640) await _assertUndatedCoursesSchema();
    if (from < 640) await reportProgress();

    // v650 (issue #5660): dive_centers.whatsapp, a center's WhatsApp number.
    // Nullable, no backfill, re-asserted in beforeOpen. The floor moves to
    // 650: an older reader would drop the number and later publish it as
    // null. Numbered 650: main is at 640, and open #5975 claims 630.
    if (from < 650) await _assertDiveCenterWhatsappColumn();
    if (from < 650) await reportProgress();

    // v670 (issue #5923): diver_settings.ccr_ascent_setpoint_stages and
    // dive_plans.ascent_setpoint_stages, the setpoints a CCR ascent rises
    // to, as JSON. Nullable, no backfill, re-asserted in beforeOpen. The
    // floor does not move. Renumbered from 464 as main passed it: a database
    // past a rung never runs it.
    if (from < 670) await _assertCcrAscentSetpointStageColumns();
    if (from < 670) await reportProgress();

    // v690 (issue #6093): dive_tanks.fill_card_id and fill_card_fills, the
    // prepaid fill card a tank was filled from and how many fills it took.
    // Nullable, no backfill, re-asserted in beforeOpen. The floor moves to
    // 690: an older reader would drop the link and later publish it as
    // null. Numbered 690: main holds 670, and open #6045 claims 680.
    if (from < 690) await _assertFillCardLinkSchema();
    if (from < 690) await reportProgress();

    // v700 (issue #5967): diver_settings.auto_assign_site_on_download and
    // use_phone_location_for_site, whether a dive computer download links
    // each new dive to the nearest own site and may use the phone's
    // position for it. Both defaulted on, no backfill; re-asserted in
    // beforeOpen. The floor does not move. Renumbered from 461, 496, 551,
    // 630 and then 670 as main passed them: a database past a rung never
    // runs it.
    if (from < 700) await _assertAutoSiteAssignmentColumns();
    if (from < 700) await reportProgress();

    // v780 (issue #6254): equipment.buyer_buddy_id, buyer_dive_center_id,
    // sale_price and sale_currency, what a gear item sold for and to whom.
    // Nullable, no backfill, re-asserted in beforeOpen. The floor moves to
    // 780: an older reader would drop the sale and later publish it as
    // null. Numbered 780: main holds 700, and open PRs claim up to 760.
    if (from < 780) await _assertEquipmentSaleColumns();
    if (from < 780) await reportProgress();

    // v790 (issue #6320): diver_settings.show_modeled_buoyancy, whether a
    // dive's page shows the modeled buoyancy below its weights. Defaulted
    // on, no backfill, re-asserted in beforeOpen. The floor does not move.
    // Numbered 790: main holds 700, and open PRs claim 701 to 780.
    if (from < 790) await _assertShowModeledBuoyancyColumn();
    if (from < 790) await reportProgress();

    // v791: Local dive energy candidates and export receipts.
    // #6048 takes v791 and #6045 follows at v792. The floor stays at v780.
    if (from < 791) await _assertDiveEnergyTables();
    if (from < 791) await reportProgress();

    // v820 (issue #5924): the gradient factors of a loop plan's open-circuit
    // bailout, on diver_settings and dive_plans. Off by default, no
    // backfill, re-asserted in beforeOpen. The floor does not move.
    // Numbered 820: main holds 791, and open PRs claim up to 810.
    if (from < 820) await _assertBailoutGradientFactorColumns();
    if (from < 820) await reportProgress();

    // v830 (issue #6271): value_optional on pre_dive_checklist_template_items
    // and pre_dive_session_items, a required step that may be done without
    // its reading. Defaulted off, no backfill; re-asserted in beforeOpen. The
    // floor does not move. Numbered 830: main holds 820, and open
    // PRs claim up to 810.
    if (from < 830) await _assertPreDiveValueOptionalColumns();
    if (from < 830) await reportProgress();

    // v840 (issue #6410): dive_computers.is_backup, whether a merge leaves
    // out the cylinders only this computer lists. Defaulted off, no backfill,
    // re-asserted in beforeOpen. The floor does not move. Numbered 840: main
    // holds 830, and open PRs claim up to 837 and 850.
    if (from < 840) await _assertDiveComputerBackupColumn();
    if (from < 840) await reportProgress();

    // v850 (issue #5686): dive_sites.shore_bearing_deg, the compass
    // bearing from the water back to shore. Nullable, no backfill,
    // re-asserted in beforeOpen. The floor does not move. Renumbered from
    // 470, 480, 760 and then 800 as main passed them: a database past a
    // rung never runs it.
    if (from < 850) await _assertSiteShoreBearingColumn();
    if (from < 850) await reportProgress();
  }
}
