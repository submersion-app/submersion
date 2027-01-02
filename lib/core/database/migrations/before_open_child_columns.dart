part of 'app_database_migrations.dart';

/// Column-only backstops for child rows that every read selects whole, split
/// out of before_open.dart to keep it under the migration file size limit.
extension BeforeOpenChildColumns on AppDatabase {
  /// Re-asserts columns a database that arrived by restore or sync-adopt, or
  /// one a renumbered rung skipped, may lack. Each is column only, with no
  /// backfill, so none can touch diver data.
  Future<void> _assertChildRowColumns() async {
    // v847: dives.recording_validity (issue #2020). A restored or sync-adopted
    // database may skip onUpgrade, so keep the additive column readable.
    await _assertDiveRecordingValidityColumn();

    // v194: dive_tanks.transmitter_serial. Every tank read selects the whole
    // row, so a database without the rung would throw on the first read.
    await _assertTankTransmitterSerialColumn();

    // v254: dive_tanks.role_source, for the same reason.
    await _assertTankRoleSourceColumn();

    // v259: dive_tanks.usage_duration (issue #1496).
    await _assertTankUsageDurationColumn();

    // v348: dive_tanks.surface_breathing_duration (issue #2930).
    await _assertTankSurfaceBreathingColumn();

    // v287: dive_tanks.passport_id (issue #2650).
    await _assertTankPassportIdColumn();

    // v417: media.dive_center_id and its index (issue #1744). Every media
    // read selects the whole row, so a database without the rung would
    // throw on the first read.
    await _assertMediaDiveCenterIdColumn();

    // v400: service_records.firmware_version (issue #5104). Every service
    // record read selects the whole row, for the same reason.
    await _assertFirmwareRecordColumn();

    // v453: service_records.service_time_minutes (issue #5851). Every
    // service record read selects the whole row.
    await _assertServiceTimeColumn();

    // v270: the weight name columns (issue #956), defaulted to ''.
    await _assertWeightLabelColumns();

    // v313: dive_centers.is_permanently_closed (issue #3379). Every center
    // read selects the whole row, for the same reason as the tank columns.
    await _assertDiveCenterClosedColumn();

    // v590: dive_centers.affiliation_numbers (issue #5661). Every center
    // read selects the whole row.
    await _assertAffiliationNumbersColumn();

    // v650: dive_centers.whatsapp (issue #5660), for the same reason.
    await _assertDiveCenterWhatsappColumn();

    // v316: transmitters.is_configured (issue #3676). Every registry read
    // selects the whole row, for the same reason as the tank columns.
    await _assertTransmitterConfiguredColumn();

    // v324: buddy card swap columns (issue #3728).
    await _assertBuddyCardColumns();

    // v438: certifications.is_archived (issue #5601). Every certification
    // read selects the whole row, for the same reason as the tank columns.
    await _assertCertificationArchiveColumn();

    // v404: divers.emergency_tag_share (issue #5060).
    await _assertEmergencyTagColumn();

    // v423: cover_media_id on dive_sites, dives and trips (issue #2023).
    // Every read of those rows selects the whole row, for the same reason
    // as the tank columns.
    await _assertCoverMediaColumns();

    // v325: trips.parent_trip_id (issue #3658). Every trip read selects the
    // whole row, for the same reason as the tank columns.
    await _assertTripParentColumn();

    // v440: a trip's own visibility scale (issue #5543). Every trip read
    // selects the whole row, for the same reason as the tank columns.
    await _assertTripVisibilityScaleColumns();

    // v330: buddies.excluded_from_rankings (issue #3624). Every buddy read
    // selects the whole row, for the same reason as the tank columns.
    await _assertBuddyExcludedFromRankingsColumn();

    // v331: equipment_locations.dive_center_id (issue #3623). Every place
    // read selects the whole row, for the same reason as the tank columns.
    await _assertEquipmentLocationCenterColumn();

    // v333: dives.gas_switches_edited (issue #32). Every dive read selects
    // the whole row, for the same reason as the tank columns.
    await _assertDiveGasSwitchesEditedColumn();

    // v334: equipment_locations.buddy_id (issue #3790), for the same reason.
    await _assertEquipmentLocationBuddyColumn();

    // v427: dive_plan_tanks.diluent_also_bailout (issue #5499). Every plan
    // read selects the whole tank row, for the same reason.
    await _assertDiluentAlsoBailoutColumn();

    // v428: dive_plans.annotations_json (issue #3533). Every plan read
    // selects the whole row, for the same reason.
    await _assertPlanAnnotationsColumn();

    // v446: dive_plans.overhead_json (issue #5534), for the same reason.
    await _assertPlanOverheadColumn();

    // v338: incidents.observation_id (issue #3062), for the same reason.
    await _assertIncidentObservationColumn();

    // v339: dive_computers.auto_download_disabled (issue #3361). Every
    // computer read selects the whole row, for the same reason as the tank
    // columns.
    await _assertDiveComputerAutoDownloadDisabledColumn();

    // v426: dive_computers' sidemount stand-in setting (issue #5484), for the
    // same reason.
    await _assertDiveComputerStandInColumns();

    // v840: dive_computers.is_backup (issue #6410), for the same reason.
    await _assertDiveComputerBackupColumn();

    // v354: dives.is_draft (issue #637). Every dive read selects the whole
    // row, for the same reason as the tank columns.
    await _assertDiveIsDraftColumn();

    // v368: dives.media_time_offset_seconds (issue #4539), for the same
    // reason.
    await _assertDiveMediaTimeOffsetColumn();

    // v382: dives.hand_set_fields (issue #4909), for the same reason.
    await _assertDiveHandSetFieldsColumn();

    // v418: dive_tanks.hand_set_fields (issue #5057), for the same reason.
    await _assertTankHandSetFieldsColumn();

    // v432: dives.removed_cylinders (issue #5520), for the same reason.
    await _assertDiveRemovedCylindersColumn();
    // v421: media.trip_id (issue #1746). Every media read selects the whole
    // row, for the same reason as the tank columns.
    await _assertMediaTripIdColumn();
    // v425: dives.swell_min_meters / swell_max_meters (issue #5197). Every
    // dive read selects the whole row, for the same reason as the tank
    // columns.
    await _assertSwellRangeColumns();

    // v384: trip_checklist_items.equipment_id (issue #4934).
    await _assertTripChecklistEquipmentColumn();

    // v385: trip_equipment.bag_equipment_id and bag_hlc (issue #4945).
    await _assertTripEquipmentBagColumn();

    // v407: dive_weights.side and weight_preset_entries.side (issue #5028).
    // Every weight and preset entry read selects the whole row, for the same
    // reason.
    await _assertWeightSideColumns();

    // v394: tank_presets.rated_capacity_cuft (issue #800). Every preset read
    // selects the whole row, for the same reason as the tank columns.
    await _assertTankPresetRatedCapacityColumn();

    // v350: sightings.abundance (issue #4337). Every sighting read selects
    // the whole row, for the same reason as the tank columns.
    await _assertSightingAbundanceColumn();

    // v402: sightings.seen_at_seconds (issue #5092), for the same reason.
    await _assertSightingSeenAtColumn();

    // v540: species.is_group (issue #5692). Every species read selects the
    // whole row, for the same reason.
    await _assertSpeciesGroupColumn();

    // v357: dive_profile_series.is_edit (issue #4386). Every series read
    // selects the whole row, for the same reason as the tank columns.
    await _assertProfileSeriesIsEditColumn();

    // v361: dive_sites.country_code (issue #4426). Every site read selects
    // the whole row. Column only: the backfill runs in the rung.
    await _assertSiteCountryCodeColumn();
    // v363: dive_sites.catalogue_id. Every site read selects the whole row.
    await _assertSiteCatalogueIdColumn();

    // v364: divers.sex, divers.birth_year and
    // diver_weight_entries.body_fat_percent (issue #4525). Every diver and
    // weight-entry read selects the whole row.
    await _assertBodyCompositionColumns();

    // v368: equipment_attributes.value_unit (issue #4534). Every attribute
    // read selects the whole row. A database that skipped the rung also
    // skipped its cylinder volume repair, so healing the column runs it.
    await _healAttributeValueUnitColumn();

    // v369: dive_sites.catalogue_answers and the catalogue columns of
    // library_site_notes. Every read of either table selects the whole row.
    await _assertSiteCatalogueAnswersColumns();

    // v388: a dive site's address, contact details and opening hours
    // (issue #5073). Every site read selects the whole row.
    await _assertSiteContactHoursColumns();

    // v422: dive_sites.dive_type_ids, a site's own dive types (issue
    // #2026). Every site read selects the whole row.
    await _assertSiteDiveTypeIdsColumn();

    // v372: buddies.country and buddies.country_code (issue #4457). Every
    // buddy read selects the whole row.
    await _assertBuddyCountryColumns();

    // v447: buddies.name_suffix (issue #5795). Every buddy read selects the
    // whole row.
    await _assertBuddyNameSuffixColumn();

    // v373: dive_centers.logo (issue #4460). Every center read selects the
    // whole row.
    await _assertDiveCenterLogoColumn();

    // v500: dive_centers.stamp_svg (issue #6013). Every center read selects
    // the whole row.
    await _assertDiveCenterStampColumn();

    // v570: dive_centers.opening_hours (issue #4667). Every center read
    // selects the whole row.
    await _assertDiveCenterOpeningHoursColumn();

    // v405: equipment.catalogue_id and equipment.catalogue_answers (issue
    // #5118). Every equipment read selects the whole row.
    await _assertEquipmentCatalogueColumns();

    // v437: dives.exposure_protection (issue #5144). Every dive read selects
    // the whole row.
    await _assertDiveExposureProtectionColumn();

    // v441: dives.weather_conditions (issue #5578). Every dive read selects
    // the whole row.
    await _assertDiveWeatherConditionsColumn();

    // v480: pre_dive_session_items.reconfirmed_at and recheck_failed_at
    // (issue #6075). Every run step read selects the whole row.
    await _assertSessionItemRecheckColumns();
    // v533: transmitters.on_rental_cylinders (issue #5838). Every registry
    // read selects the whole row.
    await _assertTransmitterRentalCylindersColumn();

    // v830: value_optional on the pre-dive template and run steps (issue
    // #6271). Every step read selects the whole row.
    await _assertPreDiveValueOptionalColumns();
  }
}
