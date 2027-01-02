import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/core/opening_hours/opening_hours_codec.dart';
import 'package:submersion/core/services/export/uddf/uddf_sighting_amount.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/imported_computer_identity.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/database/database.dart'
    show DiveDataSourcesCompanion, DiveSitesCompanion, DivesCompanion;
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_sighting_time.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/dive_log/domain/services/annotation_links.dart';
import 'package:submersion/features/dive_log/domain/services/sighting_time_bound.dart';
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_fill_repository.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart';
import 'package:submersion/features/cylinder_passports/data/services/csv_fill_importer.dart';
import 'package:submersion/features/dive_import/data/services/uddf_course_instructors.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/dive_import/data/services/imported_image.dart';
import 'package:submersion/features/dive_import/data/services/imported_dive_start_repair.dart';
import 'package:submersion/features/dive_import/data/services/additional_computer_writer.dart';
import 'package:submersion/features/dive_import/data/services/currency_restorer.dart';
import 'package:submersion/features/dive_import/data/services/import_map_readers.dart';
import 'package:submersion/features/dive_import/data/services/import_passport_adoption.dart';
import 'package:submersion/features/dive_import/data/services/import_service_clocks.dart';
import 'package:submersion/features/dive_import/data/services/import_weight_mapper.dart';
import 'package:submersion/features/dive_import/data/services/imported_profile_readers.dart';
import 'package:submersion/features/dive_import/data/services/parsed_profile_event_mapper.dart';
import 'package:submersion/features/dive_import/data/services/imported_gas_switches.dart';
import 'package:submersion/features/dive_import/data/services/equipment_set_import_order.dart';
import 'package:submersion/features/dive_import/data/services/repeated_equipment_set.dart';
import 'package:submersion/features/dive_import/data/services/restored_removed_cylinders.dart';
import 'package:submersion/features/dive_import/data/services/restored_source_attribution.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample_point.dart';
import 'package:submersion/features/dive_import/domain/import_source_file.dart';
import 'package:submersion/features/dive_import/domain/resyncable_import_formats.dart';
import 'package:submersion/features/dive_log/domain/services/dive_altitude_enricher.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_observation_repository.dart';
import 'package:submersion/features/equipment/data/services/dive_computer_gear_linker.dart';
import 'package:submersion/features/equipment/data/services/equipment_set_for_computer_linker.dart';
import 'package:submersion/features/equipment/data/services/dive_equipment_defaulter.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_observation.dart';
import 'package:submersion/features/equipment/domain/services/service_time_of_day.dart';
import 'package:submersion/features/pre_dive/data/services/checklist_dive_linker.dart';
import 'package:submersion/core/services/images/profile_photo_codec.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/dive_rating_scale.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/core/utils/number_utils.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';
import 'package:submersion/features/certifications/data/repositories/certification_currency_repository.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_computer/data/repositories/dive_computer_connection_repository.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_custom_field.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_feature_repository.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_repository.dart';
import 'package:submersion/features/dive_sites/domain/site_dive_type_ids_codec.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_dive_type_repository.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_repository.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/query/built_in_dive_type_names.dart';
import 'package:submersion/features/dive_import/data/services/import_equipment_location_linker.dart';
import 'package:submersion/features/dive_import/data/services/import_equipment_tag_linker.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_move_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_tag_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_kind_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_record_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart'
    as equipment_domain;
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_phase.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/imported_dive_trip.dart';
import 'package:submersion/features/trips/domain/services/trip_for_dive_date.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/core/text/blank_text.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_note_lines.dart';
import 'package:submersion/features/universal_import/data/services/suit_classifier.dart';
import 'package:submersion/core/text/compose_marks.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_catalogue_restorer.dart';
import 'package:submersion/features/marine_life/data/services/imported_species_resolver.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/services/payload_merger.dart';
import 'package:submersion/features/universal_import/data/models/import_tag_scopes.dart';
import 'package:submersion/features/universal_import/data/models/source_diver.dart';
import 'package:submersion/features/universal_import/data/models/undecoded_dive_log.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';
import 'package:submersion/features/universal_import/data/services/import_tank_defaults.dart';
import 'package:uuid/uuid.dart';
import 'package:submersion/features/certification_agencies/data/repositories/custom_certification_repository.dart';
import 'package:submersion/features/certification_agencies/data/services/certification_import_resolver.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';
import 'package:submersion/features/dive_sites/domain/services/site_country_code.dart';
import 'package:submersion/features/equipment/data/services/dive_set_bundle_applier.dart';
import 'package:submersion/features/universal_import/data/services/import_price_currency.dart';

/// Bundles all repositories needed for UDDF import.
class ImportRepositories {
  final TripRepository tripRepository;
  final EquipmentRepository equipmentRepository;
  final EquipmentSetRepository equipmentSetRepository;
  final BuddyRepository buddyRepository;
  final DiveCenterRepository diveCenterRepository;
  final CertificationRepository certificationRepository;
  final TagRepository tagRepository;
  final DiveTypeRepository diveTypeRepository;

  /// Optional so existing constructors and mock bundles keep working;
  /// when null, custom dive role restore is skipped.
  final DiveRoleRepository? diveRoleRepository;

  /// Optional for the same reason; when null, equipment service history in
  /// the source is skipped rather than failing the import.
  final ServiceRecordRepository? serviceRecordRepository;

  /// Optional for the same reason; when null, gear check-ins in the source
  /// are skipped (condition phase 3a).
  final EquipmentObservationRepository? equipmentObservationRepository;

  /// Optional for the same reason; when null, marine life sightings in the
  /// source are skipped rather than failing the import.
  final SpeciesRepository? speciesRepository;
  final SiteRepository siteRepository;
  final DiveRepository diveRepository;
  final TankPressureRepository tankPressureRepository;
  final CourseRepository courseRepository;

  /// Optional for the same reason; when null, the dives keep their
  /// `dive_computer_model`/`_serial` display snapshots but no
  /// `dive_computers` row is registered and no attribution is stamped
  /// (#1288).
  final DiveComputerRepository? diveComputerRepository;

  /// Optional for the same reason; when null, the file format is not
  /// recorded as one of the computer's connections (issue #3106).
  final DiveComputerConnectionRepository? diveComputerConnectionRepository;

  /// Optional so existing bundles keep compiling; when null the importer
  /// builds the default, so assembly templates (issue #1487) are restored
  /// on every path.
  final EquipmentComponentRepository? equipmentComponentRepository;

  /// Optional so existing bundles keep compiling; when null, custom site
  /// types in the source are not restored (issue #1765).
  final SiteTypeRepository? siteTypeRepository;

  /// Optional for the same reason; when null, the site type to dive type
  /// mapping in the source is not restored (issue #2026).
  final SiteTypeDiveTypeRepository? siteTypeDiveTypeRepository;

  /// Optional for the same reason; when null, imported sites are not linked
  /// to their types and tags (issue #1765).
  final SiteClassificationRepository? siteClassificationRepository;

  /// Optional so existing bundles keep compiling; when null, imported
  /// equipment is not linked to its tags (issue #1942).
  final EquipmentTagRepository? equipmentTagRepository;

  /// Optional for the same reason; when either is null, the locations in a
  /// Submersion equipment CSV are skipped (v268).
  final EquipmentLocationRepository? equipmentLocationRepository;
  final EquipmentLocationMoveRepository? equipmentLocationMoveRepository;

  /// Optional for the same reason; when null, the site features in the
  /// source are skipped rather than failing the import (issue #2200).
  final SiteFeatureRepository? siteFeatureRepository;

  /// Optional for the same reason; when null, the fills in a Submersion
  /// fills CSV are skipped rather than failing the import (cylinder
  /// passports phase 5). Both are needed: the fills repository stores the
  /// row, the passport repository finds the cylinder it links to.
  final CylinderFillRepository? cylinderFillRepository;
  final CylinderPassportRepository? cylinderPassportRepository;

  /// Optional for the same reason; when either is null, a full backup's
  /// custom service kinds and item clocks are skipped and its service
  /// records restore without a kind (issue #2651).
  final ServiceKindRepository? serviceKindRepository;
  final ServiceScheduleRepository? serviceScheduleRepository;

  /// Optional for the same reason; when null, the certification currency
  /// rows in a full backup (issue #2267) are skipped.
  final CertificationCurrencyRepository? certificationCurrencyRepository;

  const ImportRepositories({
    required this.tripRepository,
    required this.equipmentRepository,
    required this.equipmentSetRepository,
    required this.buddyRepository,
    required this.diveCenterRepository,
    required this.certificationRepository,
    required this.tagRepository,
    required this.diveTypeRepository,
    this.diveRoleRepository,
    this.serviceRecordRepository,
    this.equipmentObservationRepository,
    required this.siteRepository,
    required this.diveRepository,
    required this.tankPressureRepository,
    required this.courseRepository,
    this.diveComputerRepository,
    this.diveComputerConnectionRepository,
    this.equipmentComponentRepository,
    this.siteTypeRepository,
    this.siteTypeDiveTypeRepository,
    this.siteClassificationRepository,
    this.equipmentTagRepository,
    this.equipmentLocationRepository,
    this.equipmentLocationMoveRepository,
    this.siteFeatureRepository,
    this.speciesRepository,
    this.cylinderFillRepository,
    this.cylinderPassportRepository,
    this.serviceKindRepository,
    this.serviceScheduleRepository,
    this.certificationCurrencyRepository,
  });
}

/// Which entity types are selected for import (by index into parsed lists).
class UddfImportSelections {
  final Set<int> trips;
  final Set<int> equipment;
  final Set<int> buddies;
  final Set<int> diveCenters;
  final Set<int> certifications;
  final Set<int> tags;
  final Set<int> diveTypes;
  final Set<int> sites;

  /// Maps import-list index → existing site ID for sites the user chose to
  /// overwrite. These indices are NOT included in [sites] (which creates new
  /// entries); instead, the matching existing site is updated in place.
  final Map<int, String> siteOverrides;
  final Set<int> equipmentSets;
  final Set<int> dives;
  final Set<int> courses;
  final Set<int> fills;

  const UddfImportSelections({
    this.trips = const {},
    this.equipment = const {},
    this.buddies = const {},
    this.diveCenters = const {},
    this.certifications = const {},
    this.tags = const {},
    this.diveTypes = const {},
    this.sites = const {},
    this.siteOverrides = const {},
    this.equipmentSets = const {},
    this.dives = const {},
    this.courses = const {},
    this.fills = const {},
  });

  /// Create selections with all items selected.
  factory UddfImportSelections.selectAll(UddfImportResult data) {
    return UddfImportSelections(
      trips: _allIndices(data.trips.length),
      equipment: _allIndices(data.equipment.length),
      buddies: _allIndices(data.buddies.length),
      diveCenters: _allIndices(data.diveCenters.length),
      certifications: _allIndices(data.certifications.length),
      tags: _allIndices(data.tags.length),
      diveTypes: _allIndices(data.customDiveTypes.length),
      sites: _allIndices(data.sites.length),
      equipmentSets: _allIndices(data.equipmentSets.length),
      dives: _allIndices(data.dives.length),
      courses: _allIndices(data.courses.length),
      fills: _allIndices(data.fills.length),
    );
  }

  static Set<int> _allIndices(int count) =>
      Set<int>.from(List.generate(count, (i) => i));
}

/// Counts of imported entities per type.
class UddfEntityImportResult {
  final int trips;
  final int equipment;
  final int equipmentSets;
  final int buddies;
  final int diveCenters;
  final int certifications;
  final int tags;
  final int diveTypes;
  final int sites;
  final int dives;
  final int courses;
  final int fills;
  final List<String> diveIds;

  /// The sites this import created (not those it matched to existing
  /// sites), so logbook rules can run on them afterwards (#3513).
  final List<String> siteIds;

  /// The persisted dive id created for each imported source-dive index.
  ///
  /// Keyed by the index into the `dives` list passed to [import] (the same
  /// indices used by [UddfImportSelections.dives]), not by import order —
  /// dives are persisted oldest-first for sequential numbering, so this map
  /// is how callers recover which dive id corresponds to which input index.
  final Map<int, String> diveIdByIndex;

  /// The stored site id for each imported site's `uddfId`, created or
  /// matched to an existing site, so a picture the file attached to a site
  /// can follow it (#5944).
  final Map<String, String> siteIdByUddfId;

  /// The stored equipment id for each imported item's `uddfId`, created or
  /// matched, for the same purpose (#5944).
  final Map<String, String> equipmentIdByUddfId;

  /// How many `dive_data_sources` rows were restored from a Submersion
  /// export's `<source>` entries, rather than synthesised from the dive.
  final int restoredDataSources;

  const UddfEntityImportResult({
    this.trips = 0,
    this.equipment = 0,
    this.equipmentSets = 0,
    this.buddies = 0,
    this.diveCenters = 0,
    this.certifications = 0,
    this.tags = 0,
    this.diveTypes = 0,
    this.sites = 0,
    this.dives = 0,
    this.courses = 0,
    this.fills = 0,
    this.diveIds = const [],
    this.siteIds = const [],
    this.diveIdByIndex = const {},
    this.siteIdByUddfId = const {},
    this.equipmentIdByUddfId = const {},
    this.restoredDataSources = 0,
  });

  int get total =>
      trips +
      equipment +
      equipmentSets +
      buddies +
      diveCenters +
      certifications +
      tags +
      diveTypes +
      sites +
      dives +
      courses +
      fills;

  String get summary {
    final parts = <String>[];
    if (dives > 0) parts.add('$dives dives');
    if (sites > 0) parts.add('$sites sites');
    if (trips > 0) parts.add('$trips trips');
    if (equipment > 0) parts.add('$equipment equipment');
    if (equipmentSets > 0) parts.add('$equipmentSets equipment sets');
    if (buddies > 0) parts.add('$buddies buddies');
    if (diveCenters > 0) parts.add('$diveCenters dive centers');
    if (certifications > 0) parts.add('$certifications certifications');
    if (courses > 0) parts.add('$courses courses');
    if (diveTypes > 0) parts.add('$diveTypes custom dive types');
    if (tags > 0) parts.add('$tags tags');
    if (fills > 0) parts.add('$fills fills');
    return parts.isEmpty ? 'No data imported' : 'Imported ${parts.join(', ')}';
  }
}

/// Stateless service that creates entities from parsed UDDF data.
///
/// Takes repository instances directly (not Riverpod Ref) for testability.
/// Creates entities in dependency order, maintaining ID mappings for
/// cross-references between entity types.
class UddfEntityImporter {
  static const _uuid = Uuid();

  /// Memo key for the single-file flow, whose dives carry no `_sourceFileId`.
  /// Not a valid batch file id (those are `f<index>`), so the two can never
  /// share a slot.
  static const _singleSourceKey = '';
  final _log = LoggerService.forClass(UddfEntityImporter);

  final TankPresetEntity? _defaultTankPreset;
  final double _defaultStartPressure;
  final bool _applyDefaultTankToImports;

  /// Written to gear and service records that have no price either.
  final String _defaultPurchaseCurrency;

  /// The currency of gear prices and service costs the file gives without
  /// one (issue #6235). Null falls back to [_defaultPurchaseCurrency].
  final String? _priceCurrency;

  /// ISO 639-1 code for reverse-geocoded country/region (issue #1187).
  final String _placeNameLanguage;

  final ImportedFileRepository _importedFiles;

  /// Custom certification agencies and levels: an imported agency that names
  /// no built-in becomes one, owned by the importing diver (issue #690).
  final CustomCertificationRepository _customCertifications;

  /// Whether an agency created by an import starts shared, from the
  /// "Share by default" setting.
  final bool _shareCustomAgenciesByDefault;

  UddfEntityImporter({
    TankPresetEntity? defaultTankPreset,
    double defaultStartPressure = 200.0,
    bool applyDefaultTankToImports = false,
    String defaultPurchaseCurrency = 'USD',
    String? priceCurrency,
    String placeNameLanguage = LocationService.defaultLanguageCode,
    ImportedFileRepository? importedFiles,
    CustomCertificationRepository? customCertifications,
    bool shareCustomAgenciesByDefault = false,
  }) : _defaultTankPreset = defaultTankPreset,
       _customCertifications =
           customCertifications ?? CustomCertificationRepository(),
       _shareCustomAgenciesByDefault = shareCustomAgenciesByDefault,
       _defaultStartPressure = defaultStartPressure,
       _applyDefaultTankToImports = applyDefaultTankToImports,
       _defaultPurchaseCurrency = defaultPurchaseCurrency,
       _priceCurrency = priceCurrency,
       _placeNameLanguage = placeNameLanguage,
       _importedFiles = importedFiles ?? ImportedFileRepository();

  /// The currency of an imported [amount] whose file states [stated]. Only a
  /// price takes the currency the diver picked for the file's prices: a row
  /// without one keeps the default its editor would start with.
  String _amountCurrency(Object? stated, Object? amount) =>
      statedCurrency(stated) ??
      (isPrice(amount) ? _priceCurrency : null) ??
      _defaultPurchaseCurrency;

  /// The currency of a sold item's price. Null leaves it to the save, which
  /// takes the item's purchase currency: right when the file names that one,
  /// but otherwise the price takes the currency the diver picked.
  String? _saleCurrency(Map<String, dynamic> item) =>
      statedCurrency(item['saleCurrency']) ??
      (isPrice(item['salePrice']) &&
              statedCurrency(item['purchaseCurrency']) == null
          ? _priceCurrency
          : null);

  /// A payload site's or item's link to its built-in catalogue record, or
  /// null when the file carries none.
  static String? _catalogueIdOf(Map<String, dynamic> siteData) {
    final value = siteData['catalogueId'];
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// What the file says the diver settled about catalogue records for a
  /// payload site. Text that cannot be read is no answers.
  static SiteCatalogueAnswers _catalogueAnswersOf(
    Map<String, dynamic> siteData,
  ) {
    final value = siteData['catalogueAnswers'];
    return value is String
        ? SiteCatalogueAnswers.decode(value)
        : SiteCatalogueAnswers.empty;
  }

  /// Parse a value that may be either an enum instance or a string matching
  /// an enum name. Returns null if the value is null or unrecognised.
  /// A site's entry or exit methods from an import payload value (stored
  /// comma-joined names), or null when the payload carries none this build
  /// can read, so an overwrite keeps the site's own list rather than
  /// emptying it.
  static List<EntryMethod>? _entryMethodsOrNull(Object? value) {
    if (value is! String) return null;
    final methods = decodeEntryMethods(value);
    return methods.isEmpty ? null : methods;
  }

  static T? _parseEnum<T extends Enum>(Object? value, List<T> values) {
    if (value == null) return null;
    if (value is T) return value;
    if (value is String) {
      final lower = value.toLowerCase();
      for (final v in values) {
        if (v.name.toLowerCase() == lower) return v;
      }
    }
    return null;
  }

  /// The weather conditions a source gave (issue #5578): a set already
  /// parsed, a list of names, or the column's own JSON. Anything else, and
  /// unknown names, are none.
  static Set<WeatherCondition> _weatherConditions(Object? value) =>
      switch (value) {
        final Set<WeatherCondition> set => set,
        final String stored => decodeWeatherConditions(stored),
        final Iterable<Object?> names => parseWeatherConditionNames(
          names.whereType<String>(),
        ),
        _ => const {},
      };

  /// [value] trimmed, or null when it is not a string or is blank.
  static String? _nonBlankString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// A dive's custom fields from the `{key, value}` maps parsers emit under
  /// 'customFields' (UDDF applicationdata, CSV `custom:<key>` columns), in
  /// payload order. Entries without a key are dropped; the repository
  /// assigns ids on create.
  static List<DiveCustomField> _customFields(Object? raw) {
    if (raw is! List) return const [];
    final fields = <DiveCustomField>[];
    for (final entry in raw.whereType<Map>()) {
      final key = _nonBlankString(entry['key']);
      if (key == null) continue;
      fields.add(
        DiveCustomField(
          id: '',
          key: key,
          value: entry['value']?.toString() ?? '',
          sortOrder: fields.length,
        ),
      );
    }
    return fields;
  }

  /// Import selected entities from [data] using [repositories].
  ///
  /// Only entities at indices present in [selections] are imported.
  /// Reports progress via [onProgress] callback.
  ///
  /// If [cancelToken] is non-null, it is polled before every stage that
  /// writes new records, before each site and before each dive; once it is
  /// cancelled no such stage starts and the partial result already persisted
  /// is returned. The sites stage checks per site because it reverse
  /// geocodes each one over a throttled network lookup, so a large logbook
  /// spends minutes there (issue #3216). Every other stage is local database
  /// work.
  ///
  /// [preResolvedBuddyIds], [preResolvedTagIds], [preResolvedEquipmentIds],
  /// [preResolvedDiveCenterIds] and [preResolvedTripIds] map source refs
  /// (uddfId/name) to EXISTING database ids for flagged duplicates the
  /// reviewer chose not to import as new rows. Seeding the id mappings with
  /// them makes dive linking resolve to the existing record instead of
  /// silently dropping the association (#756, #3852).
  ///
  /// [preResolvedCertificationIds] does the same for the certifications a
  /// course earned. It stays out of the mapping currency restores from: prefs
  /// and events ride only with a certification this import created. A
  /// certification that already belongs to a course is left there, because
  /// linking moves it and courses have no dedup: a re-import would strip it
  /// from the original course for that course's twin.
  ///
  /// [preResolvedDiveTypeIds] does the same for dive types, keyed by the id
  /// the file's dives reference. The review matches a type by name before
  /// id, so a custom type the diver already has under another id (a
  /// colliding slug gets a suffix) links there (#1834).
  Future<UddfEntityImportResult> import({
    required UddfImportResult data,
    required UddfImportSelections selections,
    required ImportRepositories repositories,
    required String diverId,
    bool retainSourceDiveNumbers = false,
    Map<String, String> preResolvedBuddyIds = const {},
    Map<String, String> preResolvedTagIds = const {},
    Map<String, String> preResolvedEquipmentIds = const {},
    Map<String, String> preResolvedDiveTypeIds = const {},
    Map<String, String> preResolvedDiveCenterIds = const {},
    Map<String, String> preResolvedTripIds = const {},
    Map<String, String> preResolvedCertificationIds = const {},
    String? courseCostCurrency,
    ImportFormat? sourceFormat,
    Uint8List? sourceFileBytes,
    String? sourceFileName,
    Map<String, ImportSourceFile> sourceFilesById = const {},
    ImportProgressCallback? onProgress,
    ImportCancellationToken? cancelToken,
  }) async {
    final now = DateTime.now();
    final certResolver = CertificationImportResolver(
      _customCertifications,
      diverId: diverId,
      shareByDefault: _shareCustomAgenciesByDefault,
    );

    // ID mappings for cross-references
    final tripIdMapping = <String, String>{...preResolvedTripIds};
    final equipmentIdMapping = <String, String>{...preResolvedEquipmentIds};
    final buddyIdMapping = <String, String>{...preResolvedBuddyIds};
    final diveCenterIdMapping = <String, String>{...preResolvedDiveCenterIds};
    final tagIdMapping = <String, String>{...preResolvedTagIds};
    final diveTypeIdMapping = <String, String>{...preResolvedDiveTypeIds};
    final siteIdMapping = <String, DiveSite>{};
    final courseIdMapping = <String, String>{};
    final setIdMapping = <String, String>{};

    // Once the user cancels, no stage that writes new records starts. A
    // stage that finishes another's records (an item's components, service
    // history, tags, locations and check-ins, a certification's currency)
    // runs exactly when that stage ran, so nothing is left half imported and
    // nothing is written for a stage the cancel skipped.
    bool stopped() => cancelToken?.isCancelled ?? false;

    // Import in dependency order
    final tripsCount = stopped()
        ? 0
        : await _importTrips(
            data.trips,
            selections.trips,
            repositories.tripRepository,
            diverId,
            tripIdMapping,
            now,
            onProgress,
          );

    final equipmentRan = !stopped();
    final equipmentCount = !equipmentRan
        ? 0
        : await _importEquipment(
            data.equipment,
            selections.equipment,
            repositories.equipmentRepository,
            diverId,
            equipmentIdMapping,
            now,
            onProgress,
          );

    // Assembly templates ride with their parent item the same way.
    if (equipmentRan) {
      await _importComponents(
        data.equipment,
        selections.equipment,
        repositories.equipmentComponentRepository ??
            EquipmentComponentRepository(),
        equipmentIdMapping,
      );
    }

    // Passport ids ride on the items of a full backup (issue #2651); they
    // must land before the fills below link to them.
    if (equipmentRan && repositories.cylinderPassportRepository != null) {
      await adoptImportedPassportIds(
        data.equipment,
        equipmentIdMapping,
        repositories.cylinderPassportRepository!,
        diverId: diverId,
      );
    }

    // Custom service kinds (issue #2651) come with the gear that uses them,
    // after it exists: a backup's clocks are restored exactly below, so no
    // kind may auto-attach to a restored item on the way in. An import with
    // no gear selected, or naming no kind, reads none.
    final kindResolver =
        !equipmentRan ||
            selections.equipment.isEmpty ||
            repositories.serviceKindRepository == null ||
            !carriesServiceKinds(
              data.serviceKinds,
              data.equipment,
              data.serviceRecords,
            )
        ? const ServiceKindResolver({}, {})
        : await importServiceKinds(
            data.serviceKinds,
            repositories.serviceKindRepository!,
            diverId: diverId,
          );

    // Each created item's clocks (issue #2651): exactly the backup's,
    // merged by kind with the ones createEquipment seeded.
    // Without the kind repository no ref can resolve, so restoring would
    // drop every listed clock and then the item's defaults: leave both.
    if (equipmentRan &&
        repositories.serviceKindRepository != null &&
        repositories.serviceScheduleRepository != null) {
      await restoreServiceClocks(
        data.equipment,
        selections.equipment,
        equipmentIdMapping,
        preResolvedEquipmentIds,
        repositories.serviceScheduleRepository!,
        kindResolver,
      );
    }

    // Service history belongs to the equipment it describes, so it rides
    // along with whatever equipment was selected rather than being its own
    // choice in the wizard. A pre-resolved duplicate still mapped to its
    // seed was linked, not imported: records have no dedup, so re-attaching
    // its history would copy it onto the existing row on every re-import.
    if (equipmentRan) {
      await _importServiceRecords(
        data.serviceRecords,
        repositories.serviceRecordRepository,
        {
          for (final entry in equipmentIdMapping.entries)
            if (preResolvedEquipmentIds[entry.key] != entry.value)
              entry.key: entry.value,
        },
        now,
        kindResolver,
      );
      // A backup written before v317 restores clocks without the baseline
      // the tank's inspection dates give them (issue #3662). After the
      // records, so a clock with a service of its kind keeps counting
      // from that service. Best-effort: the gear is already in.
      try {
        await repositories.serviceScheduleRepository
            ?.anchorFromInspectionDates();
      } catch (e, stackTrace) {
        _log.error(
          'Anchoring tank clocks on their inspection dates failed; the '
          'gear was still imported',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }

    // Cylinder fills (passports phase 5) are keyed by passport id, not by
    // an imported item, so they need only the diver and the two passport
    // repositories. CsvFillImporter keeps each row's id, skips one already
    // here or deleted here, and links the fill to the diver's cylinder that
    // holds its passport id.
    final fillsCount =
        stopped() ||
            repositories.cylinderFillRepository == null ||
            repositories.cylinderPassportRepository == null
        ? 0
        : await CsvFillImporter(
            fills: repositories.cylinderFillRepository,
            passports: repositories.cylinderPassportRepository,
          ).importRows(
            data.fills,
            selected: selections.fills,
            diverId: diverId,
          );

    final buddiesCount = stopped()
        ? 0
        : await _importBuddies(
            data.buddies,
            selections.buddies,
            repositories.buddyRepository,
            repositories.certificationRepository,
            diverId,
            buddyIdMapping,
            now,
            onProgress,
            certResolver,
          );

    final diveCentersCount = stopped()
        ? 0
        : await _importDiveCenters(
            data.diveCenters,
            selections.diveCenters,
            repositories.diveCenterRepository,
            diverId,
            diveCenterIdMapping,
            now,
            onProgress,
          );

    final certIdMapping = <String, String>{};
    final certificationsRan = !stopped();
    final certificationsCount = !certificationsRan
        ? 0
        : await _importCertifications(
            data.certifications,
            selections.certifications,
            repositories.certificationRepository,
            diverId,
            certIdMapping,
            now,
            onProgress,
            certResolver,
          );

    // Certification currency (issue #2267): custom rules restore with no
    // selection step, and prefs and events ride along with the
    // certifications just created, as service records do with equipment.
    final currencyRepository = repositories.certificationCurrencyRepository;
    if (currencyRepository != null && certificationsRan) {
      await CurrencyRestorer(currencyRepository).restore(
        rules: data.currencyRules,
        prefs: data.currencyPrefs,
        events: data.currencyEvents,
        diverId: diverId,
        certIdMapping: certIdMapping,
      );
    }

    final tagsCount = stopped()
        ? 0
        : await _importTags(
            data.tags,
            selections.tags,
            repositories.tagRepository,
            diverId,
            tagIdMapping,
            now,
            onProgress,
          );

    // Equipment tags (issue #1942). Equipment imported before its tags
    // existed, so the links are made now that both have local ids.
    final equipmentTagRepository = repositories.equipmentTagRepository;
    if (equipmentTagRepository != null && equipmentRan) {
      await ImportEquipmentTagLinker(
        tags: repositories.tagRepository,
        links: equipmentTagRepository,
      ).link(
        items: data.equipment,
        equipmentIdMapping: equipmentIdMapping,
        tagIdMapping: tagIdMapping,
      );
    }

    // Equipment locations (v268), from the Submersion equipment CSV.
    final locationRepository = repositories.equipmentLocationRepository;
    final moveRepository = repositories.equipmentLocationMoveRepository;
    if (locationRepository != null && moveRepository != null && equipmentRan) {
      await ImportEquipmentLocationLinker(
        places: locationRepository,
        moves: moveRepository,
      ).link(
        items: data.equipment,
        equipmentIdMapping: equipmentIdMapping,
        diverId: diverId,
      );
    }

    final diveTypesCount = stopped()
        ? 0
        : await _importDiveTypes(
            data.customDiveTypes,
            selections.diveTypes,
            repositories.diveTypeRepository,
            diverId,
            diveTypeIdMapping,
            now,
            onProgress,
          );

    // Custom dive roles restore unconditionally (no selection UI): they are
    // tiny reference rows whose ids are referenced by imported dive_buddies
    // and dives rows. Each lands as one of this diver's roles, and
    // [roleIdMapping] points the file's id at it.
    final roleIdMapping = <String, String>{};
    final diveRoleRepository = repositories.diveRoleRepository;
    if (diveRoleRepository != null && !stopped()) {
      await _importDiveRoles(
        data.customDiveRoles,
        diveRoleRepository,
        diverId,
        roleIdMapping,
      );
    }

    // Custom site types resolve before the sites that reference them
    // (issue #1765); like dive roles they have no selection step.
    final siteTypeIdMapping = stopped()
        ? const <String, String>{}
        : await _importSiteTypes(
            data.customSiteTypes,
            repositories.siteTypeRepository,
            diverId,
          );

    // The diver's site type to dive type mapping (issue #2026), once both
    // vocabularies are in, so the file's custom ids can be mapped.
    if (!stopped()) {
      await repositories.siteTypeDiveTypeRepository?.importLinks(diverId, [
        for (final link in data.siteTypeDiveTypes)
          if (link['siteTypeId'] is String && link['diveTypeId'] is String)
            (
              siteTypeId:
                  siteTypeIdMapping[link['siteTypeId']] ??
                  link['siteTypeId'] as String,
              diveTypeId:
                  diveTypeIdMapping[link['diveTypeId']] ??
                  link['diveTypeId'] as String,
              linked: link['linked'] != false,
            ),
      ]);
    }

    final createdSiteIds = <String>[];
    final sitesCount = stopped()
        ? 0
        : await _importSites(
            data.sites,
            selections.sites,
            selections.siteOverrides,
            repositories.siteRepository,
            diverId,
            siteIdMapping,
            onProgress,
            createdSiteIds: createdSiteIds,
            restoreSiteChildren: (siteData, siteId) async {
              // A library site this profile may not edit keeps the
              // library's lists (issue #2567).
              if (!await LibraryEditStamper().mayEdit(
                siteId,
                actingDiverId: diverId,
              )) {
                return;
              }
              await _linkSiteClassification(
                siteData,
                siteId,
                siteTypeIdMapping,
                tagIdMapping,
                repositories,
                diverId,
              );
              await _restoreSiteFeatures(
                siteData,
                siteId,
                repositories,
                diverId,
              );
              // The site's own dive types (issue #2026), with the file's
              // custom dive type ids mapped; an absent key keeps the site's.
              // An id that maps to nothing here (a custom type the import
              // left out) is dropped: it could never apply.
              final ownDiveTypes = siteData['diveTypeIds'];
              if (ownDiveTypes is List) {
                final ids = <String>[];
                for (final id in ownDiveTypes.whereType<String>()) {
                  final local = diveTypeIdMapping[id] ?? id;
                  if (await repositories.diveTypeRepository.getDiveTypeById(
                        local,
                      ) !=
                      null) {
                    ids.add(local);
                  }
                }
                await repositories.siteRepository.applyImportedMetadata(
                  siteId,
                  DiveSitesCompanion(
                    diveTypeIds: Value(encodeSiteDiveTypeIds(ids)),
                  ),
                );
              }
            },
            cancelToken: cancelToken,
          );

    final equipmentSetsCount = stopped()
        ? 0
        : await _importEquipmentSets(
            data.equipmentSets,
            selections.equipmentSets,
            repositories.equipmentSetRepository,
            diverId,
            equipmentIdMapping,
            setIdMapping,
            now,
            onProgress,
          );

    final coursesCount = stopped()
        ? 0
        : await _importCourses(
            data.courses,
            selections.courses,
            repositories.courseRepository,
            diverId,
            courseIdMapping,
            buddyIdMapping,
            {
              ...await _courselessCertifications(
                preResolvedCertificationIds,
                repositories.certificationRepository,
              ),
              ...certIdMapping,
            },
            now,
            onProgress,
            certResolver,
            costCurrency: courseCostCurrency,
          );

    // The species catalogue (issue #4578) restores with no selection step,
    // like the currency rules: a species no dive sighted has no other way
    // back. Before the dives, so their sightings link to the restored rows.
    final speciesRepository = repositories.speciesRepository;
    if (speciesRepository != null && !stopped()) {
      await restoreSpeciesCatalogue(data.species, speciesRepository);
    }

    // Skipped as a whole rather than left to its own loop, which registers
    // the batch's computers before it reaches its first dive.
    final divesResult = stopped()
        ? const _DiveImportResult(0, 0)
        : await _importDives(
            data.dives,
            selections.dives,
            repositories,
            diverId,
            tripIdMapping: tripIdMapping,
            equipmentIdMapping: equipmentIdMapping,
            buddyIdMapping: buddyIdMapping,
            diveCenterIdMapping: diveCenterIdMapping,
            tagIdMapping: tagIdMapping,
            diveTypeIdMapping: diveTypeIdMapping,
            siteIdMapping: siteIdMapping,
            courseIdMapping: courseIdMapping,
            setIdMapping: setIdMapping,
            roleIdMapping: roleIdMapping,
            sourceFileName: sourceFileName ?? data.sourceFileName,
            sourceFormat: sourceFormat,
            sourceFileBytes: sourceFileBytes,
            sourceFilesById: sourceFilesById,
            retainSourceDiveNumbers: retainSourceDiveNumbers,
            sourceHasTrips: data.trips.isNotEmpty,
            now: now,
            dataSourcesByDiveRef: data.dataSourcesByDiveRef,
            onProgress: onProgress,
            cancelToken: cancelToken,
          );

    // Gear check-ins ride with the equipment they belong to and reference
    // dives, so they land only after both (condition phase 3a).
    if (equipmentRan) {
      await _importObservations(
        data.equipment,
        selections.equipment,
        repositories.equipmentObservationRepository,
        equipmentIdMapping,
        divesResult.diveIdBySourceUuid,
        diverId,
      );
    }

    return UddfEntityImportResult(
      trips: tripsCount,
      equipment: equipmentCount,
      equipmentSets: equipmentSetsCount,
      buddies: buddiesCount + divesResult.inlineBuddies,
      diveCenters: diveCentersCount,
      certifications: certificationsCount,
      tags: tagsCount,
      diveTypes: diveTypesCount,
      sites: sitesCount,
      dives: divesResult.count,
      courses: coursesCount,
      fills: fillsCount,
      diveIds: divesResult.diveIds,
      siteIds: createdSiteIds,
      diveIdByIndex: divesResult.diveIdByIndex,
      siteIdByUddfId: {
        for (final entry in siteIdMapping.entries) entry.key: entry.value.id,
      },
      equipmentIdByUddfId: Map.of(equipmentIdMapping),
      restoredDataSources: divesResult.restoredDataSources,
    );
  }

  // -- Trip import --

  Future<int> _importTrips(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    TripRepository repository,
    String diverId,
    Map<String, String> idMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.trips, 0, selected.length);
    var count = 0;

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final tripData = items[i];
      final name = tripData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final uddfId = tripData['uddfId'] as String?;
      final newId = _uuid.v4();

      final tripTypeStr = tripData['tripType'] as String?;
      // A trip exported with no dates stays undated (issue #5287), as does
      // one marked so that carries only one date: never half a pair. Any
      // other trip without them is dated on the import day, as before.
      final (start, end) = switch ((
        tripData['startDate'] as DateTime?,
        tripData['endDate'] as DateTime?,
      )) {
        (final s?, final e?) => (s, e),
        _ when tripData[tripDatesNotSetKey] == true => (null, null),
        (final s, final e) => (s ?? now, e ?? now),
      };
      final trip = Trip(
        id: newId,
        diverId: diverId,
        name: name,
        startDate: start,
        endDate: end,
        location: tripData['location'] as String?,
        resortName: tripData['resortName'] as String?,
        liveaboardName: tripData['liveaboardName'] as String?,
        tripType: tripTypeStr != null
            ? TripType.fromName(tripTypeStr)
            : TripType.shore,
        notes: tripData['notes'] as String? ?? '',
        visibilityScalePreset: tripVisibilityPresetFrom(
          tripData['visibilityScale'] as String?,
        ),
        visibilityExcellentM: tripData['visibilityExcellentM'] as double?,
        visibilityGoodM: tripData['visibilityGoodM'] as double?,
        visibilityModerateM: tripData['visibilityModerateM'] as double?,
        createdAt: now,
        updatedAt: now,
      );

      await repository.createTrip(trip);
      if (uddfId != null) idMapping[uddfId] = newId;
      count++;
      onProgress?.call(ImportPhase.trips, count, selected.length);
    }

    return count;
  }

  // -- Equipment service history --

  /// Persists service records for equipment that was actually imported.
  ///
  /// Each record names its owner through `equipmentRef`, the same key
  /// `_importEquipment` registered in [equipmentIdMapping], which must hold
  /// only the items this import created. Records whose equipment was not
  /// imported (deselected, or a dangling reference) are skipped; a service
  /// record with no item to attach to is unreachable.
  Future<int> _importServiceRecords(
    List<Map<String, dynamic>> items,
    ServiceRecordRepository? repository,
    Map<String, String> equipmentIdMapping,
    DateTime now,
    ServiceKindResolver kinds,
  ) async {
    if (repository == null || items.isEmpty) return 0;
    var count = 0;

    for (final recordData in items) {
      final ref = recordData['equipmentRef'] as String?;
      if (ref == null) continue;
      final equipmentId = equipmentIdMapping[ref];
      if (equipmentId == null) continue;

      final serviceDate = recordData['serviceDate'] as DateTime?;
      if (serviceDate == null) continue;

      final record = equipment_domain.ServiceRecord(
        id: _uuid.v4(),
        equipmentId: equipmentId,
        serviceCategory:
            _parseEnum(recordData['serviceCategory'], ServiceCategory.values) ??
            ServiceCategory.other,
        serviceKindId: kinds.resolve(recordData['serviceKindRef'] as String?),
        serviceDate: importedServiceDate(serviceDate),
        serviceTimeMinutes: recordData['serviceTimeMinutes'] as int?,
        provider: recordData['provider'] as String?,
        cost: asDoubleOrNull(recordData['cost']),
        currency: _amountCurrency(recordData['currency'], recordData['cost']),
        nextServiceDue: recordData['nextServiceDue'] as DateTime?,
        notes: recordData['notes'] as String? ?? '',
        firmwareVersion: recordData['firmwareVersion'] as String?,
        createdAt: now,
        updatedAt: now,
      );

      try {
        // The backup restores the item's firmware version itself (#5104).
        await repository.createRecord(record, followFirmware: false);
        count++;
      } catch (_) {
        // One bad record must not abort the import.
      }
    }

    return count;
  }

  // -- Equipment import --

  Future<int> _importEquipment(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    EquipmentRepository repository,
    String diverId,
    Map<String, String> idMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.equipment, 0, selected.length);
    var count = 0;

    // An item with no id is keyed by its name, as the import wizard keys a
    // duplicate, so its tags still link (issue #1942). A name two id-less
    // items in the file share (selected or not) would link one item's tags
    // to the other, so it keys neither.
    final idlessNameCounts = ImportEquipmentTagLinker.countIdlessEquipmentNames(
      items,
    );

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final equipData = items[i];
      final name = equipData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final uddfId = equipData['uddfId'] as String?;
      final newId = _uuid.v4();

      final equipType = _parseEquipmentType(equipData['type']);
      final equipStatus = _parseEquipmentStatus(equipData['status']);

      final sizeText = (equipData['size'] as String?)?.trim();
      final size = sizeText == null || sizeText.isEmpty ? null : sizeText;
      final thickness = _importedThickness(
        newId,
        equipType,
        equipData['thickness'],
      );

      final item = EquipmentItem(
        id: newId,
        diverId: diverId,
        name: name,
        type: equipType,
        brand: equipData['brand'] as String?,
        model: equipData['model'] as String?,
        serialNumber: equipData['serialNumber'] as String?,
        status: equipStatus,
        purchaseDate: equipData['purchaseDate'] as DateTime?,
        purchasePrice: equipData['purchasePrice'] as double?,
        purchaseCurrency: _amountCurrency(
          equipData['purchaseCurrency'],
          equipData['purchasePrice'],
        ),
        // Kept by the save only when the item is Sold (issue #6254).
        salePrice: equipData['salePrice'] as double?,
        saleCurrency: _saleCurrency(equipData),
        lastServiceDate: equipData['lastServiceDate'] as DateTime?,
        serviceIntervalDays: equipData['serviceIntervalDays'] as int?,
        notes: equipData['notes'] as String? ?? '',
        isActive: equipData['isActive'] as bool? ?? true,
        catalogueId: _catalogueIdOf(equipData),
        catalogueAnswers: EquipmentCatalogueAnswers.decode(
          equipData['catalogueAnswers'] as String?,
        ),
        attributes: [
          if (size != null)
            EquipmentAttribute.curated(
              equipmentId: newId,
              key: EquipmentAttrKeys.size,
              valueText: size,
            ),
          ?thickness,
          // Every other attribute the source carried (the Submersion CSV
          // writes them all; issue #1813). A size or thickness in the list
          // defers to the dedicated key above.
          ...equipmentAttributesFromImport(
            equipData['attributes'],
            equipmentId: newId,
            newId: _uuid.v4,
            takenKeys: {
              if (size != null) EquipmentAttrKeys.size,
              if (thickness != null) EquipmentAttrKeys.thicknessMm,
            },
          ),
        ],
      );

      await repository.createEquipment(item);
      if (uddfId != null) {
        idMapping[uddfId] = newId;
      } else if (idlessNameCounts[name] == 1) {
        idMapping.putIfAbsent(name, () => newId);
      }
      count++;
      onProgress?.call(ImportPhase.equipment, count, selected.length);
    }

    // Second pass: parent links (condition phase 3a). A child may precede
    // its parent in the file, so links resolve only once every selected
    // item has an id. A parent that was not imported leaves the child
    // unlinked rather than dangling.
    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final equipData = items[i];
      final uddfId = equipData['uddfId'] as String?;
      final parentRef = equipData['parentRef'] as String?;
      if (uddfId == null || parentRef == null) continue;
      final childId = idMapping[uddfId];
      final parentId = idMapping[parentRef];
      if (childId == null || parentId == null) continue;
      final created = await repository.getEquipmentById(childId);
      if (created == null) continue;
      try {
        await repository.updateEquipment(
          created.copyWith(parentEquipmentId: parentId),
        );
      } catch (_) {
        // A bad link must not abort the import; the child stays unlinked.
      }
    }

    return count;
  }

  /// Persists the check-ins carried under each imported item (condition
  /// phase 3a). Runs after dives so a `diveRef` can resolve through the
  /// dive's UDDF id; an unresolved reference becomes a bench observation.
  Future<int> _importObservations(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    EquipmentObservationRepository? repository,
    Map<String, String> equipmentIdMapping,
    Map<String, String> diveIdBySourceUuid,
    String diverId,
  ) async {
    if (repository == null) return 0;
    var count = 0;
    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final equipData = items[i];
      final uddfId = equipData['uddfId'] as String?;
      final equipmentId = uddfId == null ? null : equipmentIdMapping[uddfId];
      if (equipmentId == null) continue;
      final raw = equipData['observations'];
      if (raw is! List) continue;
      for (final entry in raw) {
        if (entry is! Map) continue;
        final observedAt = entry['observedAt'] as DateTime?;
        if (observedAt == null) continue;
        final diveRef = entry['diveRef'] as String?;
        final tags = entry['tags'];
        final tagNames = [
          if (tags is List)
            for (final t in tags)
              if (t is String) t,
        ];
        try {
          await repository.create(
            equipmentId: equipmentId,
            diveId: diveRef == null ? null : diveIdBySourceUuid[diveRef],
            diverId: diverId,
            observedAt: observedAt,
            status: ObservationStatus.fromDbValue(entry['status'] as String?),
            issueTags: [
              for (final t in tagNames) ?ObservationTag.fromDbValue(t),
            ],
            // A file from a newer build can name tags this one cannot;
            // they are kept so the row writes them back rather than
            // deleting them.
            unrecognizedTags: [
              for (final t in tagNames)
                if (ObservationTag.fromDbValue(t) == null) t,
            ],
            note: entry['note'] as String? ?? '',
          );
          count++;
        } catch (_) {
          // One bad row must not abort the import.
        }
      }
    }
    return count;
  }

  // -- Buddy import --

  Future<int> _importBuddies(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    BuddyRepository repository,
    CertificationRepository certRepository,
    String diverId,
    Map<String, String> idMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
    CertificationImportResolver certResolver,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.buddies, 0, selected.length);
    var count = 0;

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final buddyData = items[i];
      final name = buddyData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final uddfId = buddyData['uddfId'] as String?;
      final newId = _uuid.v4();

      final buddy = Buddy(
        id: newId,
        diverId: diverId,
        name: name,
        // From the backup's private block (issue #5795); never the name.
        nameSuffix: buddyData['nameSuffix'] as String?,
        email: buddyData['email'] as String?,
        phone: buddyData['phone'] as String?,
        // The repository reads the country code from the text.
        country: buddyData['country'] as String?,
        photo: await importedImage(buddyData['photo'], ImageEncodeSpec.avatar),
        notes: buddyData['notes'] as String? ?? '',
        createdAt: now,
        updatedAt: now,
      );

      await repository.createBuddy(buddy);

      // Cards another app lists for the buddy, each a full one (issue #6150).
      final cards = [
        if (buddyData['certifications'] case final List<dynamic> listed)
          for (final card in listed.whereType<Map<String, dynamic>>())
            if (card['name'] case final String cardName
                when cardName.isNotEmpty)
              await _certificationFrom(
                card,
                id: '',
                name: cardName,
                buddyId: newId,
                now: now,
                certResolver: certResolver,
              ),
      ];
      for (final card in cards) {
        await certRepository.createCertification(card);
      }

      // issue #553: buddy certs live in the certifications table now (setting
      // them on the Buddy entity would be ignored). Create a buddy-owned cert
      // row from the parsed certification, if any.
      final levelText = _certificationText(buddyData['certificationLevel']);
      final agencyText = _certificationText(buddyData['certificationAgency']);
      // An agency that names no built-in becomes a custom agency (issue
      // #690); level text that matches nothing is dropped, as before, so it
      // alone never creates a certification.
      final givenAgencyId = agencyText == null
          ? null
          : await certResolver.agencyId(agencyText);
      final agencyId = givenAgencyId ?? CertificationAgency.other.name;
      final levelId = await certResolver.levelId(agencyId, levelText);
      // Two files merged on the buddy's name can both hold this card; the
      // listed one says more.
      final alreadyListed = cards.any(
        (card) =>
            card.agency == agencyId &&
            (levelId == null || card.level == levelId),
      );
      if (!alreadyListed && (levelId != null || givenAgencyId != null)) {
        await certRepository.createCertification(
          Certification(
            id: '',
            buddyId: newId,
            name:
                CertificationLevel.fromId(levelId)?.displayName ??
                (levelId != null ? levelText : null) ??
                CertificationAgency.fromId(agencyId)?.displayName ??
                agencyText ??
                name,
            agency: agencyId,
            level: levelId,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      if (uddfId != null) idMapping[uddfId] = newId;
      count++;
      onProgress?.call(ImportPhase.buddies, count, selected.length);
    }

    return count;
  }

  // -- Dive Center import --

  Future<int> _importDiveCenters(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    DiveCenterRepository repository,
    String diverId,
    Map<String, String> idMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.diveCenters, 0, selected.length);
    var count = 0;

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final centerData = items[i];
      final name = centerData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final uddfId = centerData['uddfId'] as String?;
      final newId = _uuid.v4();

      final affiliations = _parseStringList(centerData['affiliations']);

      final center = DiveCenter(
        id: newId,
        diverId: diverId,
        name: name,
        street: centerData['street'] as String?,
        city: centerData['city'] as String?,
        stateProvince: centerData['stateProvince'] as String?,
        postalCode: centerData['postalCode'] as String?,
        latitude: centerData['latitude'] as double?,
        longitude: centerData['longitude'] as double?,
        country: centerData['country'] as String?,
        phone: centerData['phone'] as String?,
        whatsapp: centerData['whatsapp'] as String?,
        email: centerData['email'] as String?,
        website: centerData['website'] as String?,
        affiliations: affiliations,
        affiliationNumbers: switch (centerData['affiliationNumbers']) {
          final Map<String, String> numbers => numbers,
          _ => const {},
        },
        rating: centerData['rating'] as double?,
        notes: centerData['notes'] as String? ?? '',
        openingHours: decodeOpeningHours(centerData['openingHours'] as String?),
        fillOpensAt: centerData['fillOpensAt'] as int?,
        fillClosesAt: centerData['fillClosesAt'] as int?,
        isPermanentlyClosed:
            centerData['isPermanentlyClosed'] as bool? ?? false,
        createdAt: now,
        updatedAt: now,
      );

      await repository.createDiveCenter(center);
      if (uddfId != null) idMapping[uddfId] = newId;
      count++;
      onProgress?.call(ImportPhase.diveCenters, count, selected.length);
    }

    return count;
  }

  // -- Certification import --

  Future<int> _importCertifications(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    CertificationRepository repository,
    String diverId,
    Map<String, String> idMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
    CertificationImportResolver certResolver,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.certifications, 0, selected.length);
    var count = 0;

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final certData = items[i];
      final name = certData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final newId = _uuid.v4();
      final certification = await _certificationFrom(
        certData,
        id: newId,
        name: name,
        diverId: diverId,
        now: now,
        certResolver: certResolver,
      );

      await repository.createCertification(certification);
      final uddfId = certData['uddfId'];
      if (uddfId is String && uddfId.isNotEmpty) idMapping[uddfId] = newId;
      count++;
      onProgress?.call(ImportPhase.certifications, count, selected.length);
    }

    return count;
  }

  /// The certification a parsed card describes, held by a diver or a buddy.
  Future<Certification> _certificationFrom(
    Map<String, dynamic> certData, {
    required String id,
    required String name,
    required DateTime now,
    required CertificationImportResolver certResolver,
    String? diverId,
    String? buddyId,
  }) async {
    final agency = await certResolver.agencyId(
      _certificationText(certData['agency']),
    );
    return Certification(
      id: id,
      diverId: diverId,
      buddyId: buddyId,
      name: name,
      agency: agency,
      level: await certResolver.levelId(
        agency,
        _certificationText(certData['level']),
      ),
      cardNumber: certData['cardNumber'] as String?,
      issueDate: certData['issueDate'] as DateTime?,
      expiryDate: certData['expiryDate'] as DateTime?,
      instructorName: certData['instructorName'] as String?,
      instructorNumber: certData['instructorNumber'] as String?,
      photoFront: await importedImage(
        certData['photoFront'],
        ImageEncodeSpec.certificationCard,
      ),
      photoBack: await importedImage(
        certData['photoBack'],
        ImageEncodeSpec.certificationCard,
      ),
      notes: certData['notes'] as String? ?? '',
      createdAt: now,
      updatedAt: now,
    );
  }

  // -- Tag import --

  Future<int> _importTags(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    TagRepository repository,
    String diverId,
    Map<String, String> idMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.tags, 0, selected.length);
    var count = 0;

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final tagData = items[i];
      final name = tagData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final uddfId = tagData['uddfId'] as String?;

      // Reuse the tag this diver already has by that name rather than
      // minting a second uuid for it, the same guard _importDiveTypes
      // applies to colliding slugs. `tags` is uniquely indexed on (diver
      // scope, case-folded name) since v149, so a blind mint would collide
      // (#1032). Scopes (issues #1765, #1942): a file that says nothing
      // about one keeps its default, and a site or item that references
      // the tag widens it later.
      final scopes = importedTagScopes(tagData);

      final existing = await repository.getTagByName(name, diverId: diverId);
      if (existing != null) {
        if (uddfId != null) idMapping[uddfId] = existing.id;
        // Keep every use the file gives the tag, in one write.
        if (!existing.scopes.containsAll(scopes)) {
          await repository.widenTag(existing, scopes);
        }
        continue;
      }

      final newId = _uuid.v4();
      final tag = Tag(
        id: newId,
        diverId: diverId,
        name: name,
        // The parser stores the color under `colorHex`; reading `color`
        // alone dropped every imported tag's color. `color` stays as a
        // fallback for maps other adapters build.
        colorHex: tagData['colorHex'] as String? ?? tagData['color'] as String?,
        createdAt: now,
        updatedAt: now,
        // A backup's stated scopes, or everywhere for a tag the source
        // gives no scopes for (issue #4407).
        scopes: importedNewTagScopes(tagData),
      );

      // One that took the name meanwhile is widened only as an existing
      // tag is above.
      final created = await repository.createTag(tag, widenExistingTo: scopes);
      // The incumbent's id when one took the name meanwhile, not [newId].
      if (uddfId != null) idMapping[uddfId] = created.id;
      count++;
      onProgress?.call(ImportPhase.tags, count, selected.length);
    }

    return count;
  }

  // -- Site features (issue #2200) --

  /// Restores the features carried on [siteData] onto [siteId].
  ///
  /// A union, never a replacement, for the same reason the classification
  /// link is one: an import must not take away a marker the diver placed
  /// here. A feature already on the site with the same type at the same
  /// point is left alone, so importing the same file twice does not double
  /// its markers. Points are compared at the six decimals every exporter
  /// writes, which is finer than a diver can place a marker.
  ///
  /// The type is restored as the raw name the file carried, never parsed
  /// through the enum, so a type from a newer build survives.
  Future<void> _restoreSiteFeatures(
    Map<String, dynamic> siteData,
    String siteId,
    ImportRepositories repos,
    String? diverId,
  ) async {
    final repository = repos.siteFeatureRepository;
    if (repository == null) return;
    final incoming = siteData['siteFeatures'];
    if (incoming is! List) return;

    String keyOf(String typeName, double latitude, double longitude) =>
        '$typeName@${latitude.toStringAsFixed(6)}'
        ',${longitude.toStringAsFixed(6)}';

    final seen = {
      for (final feature in await repository.getFeaturesForSite(siteId))
        keyOf(feature.typeName, feature.latitude, feature.longitude),
    };

    for (final entry in incoming.whereType<Map<String, dynamic>>()) {
      final typeName = (entry['typeName'] as String?)?.trim();
      final latitude = (entry['latitude'] as num?)?.toDouble();
      final longitude = (entry['longitude'] as num?)?.toDouble();
      if (typeName == null || typeName.isEmpty) continue;
      if (latitude == null || longitude == null) continue;
      if (!seen.add(keyOf(typeName, latitude, longitude))) continue;
      await repository.addFeature(
        actingDiverId: diverId,
        siteId: siteId,
        typeName: typeName,
        name: entry['name'] as String? ?? '',
        latitude: latitude,
        longitude: longitude,
        bearingDeg: (entry['bearingDeg'] as num?)?.toDouble(),
        depthMeters: (entry['depthMeters'] as num?)?.toDouble(),
        notes: entry['notes'] as String? ?? '',
      );
    }
  }

  // -- Site types and site tags (issue #1765) --

  /// Whether [siteData] carries any child data to restore alongside the
  /// site itself: a type or tag reference (issue #1765) or a site feature
  /// (issue #2200). Most sources carry none, and they should not pay for
  /// the classification and feature reads.
  static bool _hasSiteChildData(Map<String, dynamic> siteData) =>
      siteData['siteTypeRefs'] is List ||
      siteData['suggestedSiteTypeRefs'] is List ||
      siteData['tagRefs'] is List ||
      siteData['siteTypeNames'] is List ||
      siteData['siteTagNames'] is List ||
      siteData['siteFeatures'] is List ||
      // A site's own dive types (issue #2026).
      siteData['diveTypeIds'] is List;

  /// Resolves the file's custom site types to local ids: an existing custom
  /// type of the same name is reused, otherwise one is created. Returns file
  /// id -> local id. Empty when there is no repository to restore into.
  Future<Map<String, String>> _importSiteTypes(
    List<Map<String, dynamic>> items,
    SiteTypeRepository? repository,
    String diverId,
  ) async {
    final mapping = <String, String>{};
    if (repository == null) return mapping;
    for (final data in items) {
      final fileId = data['id'] as String?;
      final name = (data['name'] as String?)?.trim();
      if (fileId == null || name == null || name.isEmpty) continue;
      final existing = await repository.getCustomSiteTypeByName(
        name,
        diverId: diverId,
      );
      if (existing != null) {
        mapping[fileId] = existing.id;
        continue;
      }
      final created = await repository.createSiteType(
        SiteTypeEntity.create(
          id: SiteTypeEntity.generateSlug(name),
          name: name,
          diverId: diverId,
          sortOrder: data['sortOrder'] as int? ?? 0,
        ),
      );
      mapping[fileId] = created.id;
    }
    return mapping;
  }

  /// Links an imported site to its types and tags. Always a union: an
  /// import never removes a type or tag the site already has.
  ///
  /// `siteTypeRefs` (UDDF) always apply. `suggestedSiteTypeRefs` (importers
  /// that infer a type, such as Shearwater's Environment) apply only while
  /// the site has no types, so they never override the diver's own choice.
  /// A tag a site references is widened to sites.
  ///
  /// `siteTypeNames` and `siteTagNames` are the sites CSV's form of the same
  /// two links (issue #2201). A flat CSV has nowhere to declare definitions,
  /// so it carries names and they are resolved here: a name matching a
  /// built-in type uses the built-in, and anything else reuses this diver's
  /// custom type or tag of that name, or creates one.
  Future<void> _linkSiteClassification(
    Map<String, dynamic> siteData,
    String siteId,
    Map<String, String> siteTypeIdMapping,
    Map<String, String> tagIdMapping,
    ImportRepositories repos,
    String diverId,
  ) async {
    final classification = repos.siteClassificationRepository;
    if (classification == null) return;
    final types = repos.siteTypeRepository;

    Future<List<String>> resolveTypes(Object? refs) async {
      final out = <String>[];
      for (final ref
          in refs is List ? refs.whereType<String>() : const <String>[]) {
        final local = siteTypeIdMapping[ref];
        if (local != null) {
          out.add(local);
        } else if ((await types?.getSiteTypeById(ref))?.isBuiltIn ?? false) {
          out.add(ref);
        }
      }
      return out;
    }

    /// Type ids for the CSV's plain names, creating a custom type for a
    /// name this library does not know yet.
    ///
    /// [byName] is seeded from the library and then absorbs each type this
    /// loop creates, because `createSiteType` mints a fresh id per call: a
    /// name repeated in one cell, in any casing, would otherwise create a
    /// row per occurrence and leave the site reading "Mine, Mine".
    Future<List<String>> resolveTypeNames(Object? names) async {
      if (types == null || names is! List) return const [];
      final byName = <String, String>{
        for (final type in await types.getAllSiteTypes(diverId: diverId))
          type.name.toLowerCase(): type.id,
      };
      final out = <String>[];
      for (final name in names.whereType<String>()) {
        final trimmed = name.trim();
        if (trimmed.isEmpty) continue;
        final existing = byName[trimmed.toLowerCase()];
        if (existing != null) {
          out.add(existing);
          continue;
        }
        final created = await types.createSiteType(
          SiteTypeEntity.create(
            id: SiteTypeEntity.generateSlug(trimmed),
            name: trimmed,
            diverId: diverId,
          ),
        );
        byName[trimmed.toLowerCase()] = created.id;
        out.add(created.id);
      }
      return out;
    }

    await classification.addTypes(siteId, [
      ...await resolveTypes(siteData['siteTypeRefs']),
      ...await resolveTypeNames(siteData['siteTypeNames']),
    ], actingDiverId: diverId);

    final suggested = await resolveTypes(siteData['suggestedSiteTypeRefs']);
    if (suggested.isNotEmpty &&
        (await classification.getTypesForSite(siteId)).isEmpty) {
      await classification.addTypes(siteId, suggested, actingDiverId: diverId);
    }

    final tagRefs = siteData['tagRefs'];
    final tagIds = <String>[
      for (final ref
          in tagRefs is List ? tagRefs.whereType<String>() : const <String>[])
        ?tagIdMapping[ref],
    ];
    // The sites CSV's plain tag names (issue #2201): reuse this diver's tag
    // of that name, widened to sites, or create it for every scope (#4407).
    final tagNames = siteData['siteTagNames'];
    for (final name
        in tagNames is List ? tagNames.whereType<String>() : const <String>[]) {
      final trimmed = name.trim();
      if (trimmed.isEmpty) continue;
      final tag = await repos.tagRepository.getOrCreateTag(
        trimmed,
        diverId: diverId,
        scope: TagScope.sites,
      );
      tagIds.add(tag.id);
    }
    for (final tagId in tagIds) {
      final tag = await repos.tagRepository.getTagById(tagId);
      if (tag != null && !tag.appliesTo(TagScope.sites)) {
        await repos.tagRepository.getOrCreateTag(
          tag.name,
          diverId: tag.diverId,
          scope: TagScope.sites,
        );
      }
    }
    await classification.addTags(siteId, tagIds, actingDiverId: diverId);
  }

  // -- Dive Type import --

  /// A dive's type [ids] as stored: each through [idMapping] (the type it
  /// resolved to on import), in order and without repeats, since two source
  /// ids can resolve to one type.
  static List<String> _resolveDiveTypeIds(
    List<String> ids,
    Map<String, String> idMapping,
  ) {
    final resolved = <String>[];
    for (final id in ids) {
      final stored = idMapping[id] ?? id;
      if (!resolved.contains(stored)) resolved.add(stored);
    }
    return resolved;
  }

  /// Whether the incoming type [typeData], named [name] under [id], is the
  /// [existing] row on that id: the same name, ignoring case, or a name that
  /// says nothing about the type beyond its id. That is one the parser built
  /// from the id (`nameFromId`), or the capitalized id, which is how exports
  /// before #1834 wrote every type.
  ///
  /// A built-in type also goes by every name the app shows for it (issue
  /// #6232), unless the file declares the type as the diver's own
  /// (`isBuiltIn` false): an upgraded library can hold one on a built-in id.
  static bool _isSameDiveType(
    DiveTypeEntity existing,
    String id,
    String name,
    Map<String, dynamic> typeData,
  ) {
    final incoming = composeMarks(name.trim().toLowerCase());
    return composeMarks(existing.name.trim().toLowerCase()) == incoming ||
        typeData['nameFromId'] == true ||
        Dive.capitalizedDiveTypeSlug(id).toLowerCase() == incoming ||
        (existing.isBuiltIn &&
            typeData['isBuiltIn'] != false &&
            builtInDiveTypeIdNamed(name) == existing.id);
  }

  /// Imports the selected custom types, recording in [idMapping] the id each
  /// one was stored under, keyed by the id the file's dives reference.
  Future<int> _importDiveTypes(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    DiveTypeRepository repository,
    String diverId,
    Map<String, String> idMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.diveTypes, 0, selected.length);
    var count = 0;

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final typeData = items[i];
      final name = typeData['name'] as String?;
      final isBuiltIn = typeData['isBuiltIn'] as bool? ?? false;
      if (isBuiltIn || name == null || name.isEmpty) continue;

      final sourceId = typeData['id'] as String?;
      final typeId = sourceId ?? DiveTypeEntity.generateSlug(name);

      // createDiveType does not reject a colliding id - it suffixes it and
      // inserts anyway. Without this check a source whose vocabulary overlaps
      // the built-ins ("Shore", "Boat", "Night") would add a near-duplicate
      // custom type beside every one of them. A row that is another type
      // under the same id is not reused: the incoming type is created under
      // the suffixed id, and its dives follow the mapping (#1834).
      final existing = await repository.getDiveTypeById(typeId);
      if (existing != null &&
          _isSameDiveType(existing, typeId, name, typeData)) {
        continue;
      }

      final diveType = DiveTypeEntity(
        id: typeId,
        diverId: diverId,
        name: name,
        isBuiltIn: false,
        sortOrder: typeData['sortOrder'] as int? ?? 100,
        createdAt: now,
        updatedAt: now,
      );

      try {
        final created = await repository.createDiveType(diveType);
        if (sourceId != null) idMapping[sourceId] = created.id;
        count++;
      } catch (_) {
        // Ignore duplicates — dive type may already exist with same slug
      }
      onProgress?.call(ImportPhase.diveTypes, count, selected.length);
    }

    return count;
  }

  /// Lands each custom role of the file as one of [diverId]'s roles and
  /// records where in [idMapping] (file id to local id).
  ///
  /// Custom roles are diver-scoped (#1806). A role keeps its id when that
  /// id is free (#551), so a restore onto a new device leaves every link
  /// as written. The same backup restored into a second profile finds the
  /// id taken by the first, so this profile gets its own copy under a new
  /// id. Before either, the diver's own role wins: one already holding the
  /// id (a repeat restore), then one with the same name, so neither path
  /// adds a second "Photographer" to the diver's list.
  Future<int> _importDiveRoles(
    List<Map<String, dynamic>> items,
    DiveRoleRepository repository,
    String diverId,
    Map<String, String> idMapping,
  ) async {
    if (items.isEmpty) return 0;
    var count = 0;
    final ownIdsByName = <String, String>{};
    try {
      for (final role in await repository.getAllDiveRoles(diverId: diverId)) {
        if (!role.isBuiltIn) {
          ownIdsByName.putIfAbsent(_roleNameKey(role.name), () => role.id);
        }
      }
    } catch (e, stackTrace) {
      _log.error(
        'Failed to list dive roles; custom roles not restored',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }

    for (final roleData in items) {
      final name = roleData['name'] as String?;
      final id = roleData['id'] as String?;
      final isBuiltIn = roleData['isBuiltIn'] as bool? ?? false;
      if (isBuiltIn || id == null || name == null || name.trim().isEmpty) {
        continue;
      }
      // A built-in id is never a custom role, and remapping it would move
      // every link using the built-in onto the copy.
      if (DiveRole.builtInIds.contains(id)) continue;

      try {
        final existing = await repository.getDiveRoleById(id);
        final nameKey = _roleNameKey(name);
        var localId = existing?.diverId == diverId ? id : ownIdsByName[nameKey];
        if (localId == null) {
          final newId = existing == null ? id : _uuid.v4();
          final imported = await repository.importDiveRole(
            id: newId,
            name: name,
            diverId: diverId,
            sortOrder: roleData['sortOrder'] as int? ?? 100,
          );
          if (imported) count++;
          localId = newId;
          ownIdsByName[nameKey] = newId;
        }
        idMapping[id] = localId;
      } catch (e, stackTrace) {
        // Links naming this role fall back as for a role that never
        // arrived; the rest of the import goes on.
        _log.error(
          'Failed to restore dive role: $id',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
    return count;
  }

  static String _roleNameKey(String name) => name.trim().toLowerCase();

  // -- Site import --

  /// How close a deselected site must be to an existing row to bind to it
  /// when their names differ. Matches the radius `ImportDuplicateChecker`
  /// uses to flag the site as a duplicate in the first place.
  static const double _siteProximityMeters = 100;

  /// Nearest existing site within [_siteProximityMeters] of [item]'s
  /// coordinates, or null when the item has no coordinates or nothing sits
  /// close enough.
  DiveSite? _nearestExistingSite(
    List<DiveSite> existingSites,
    Map<String, dynamic> item,
  ) {
    final point = ImportSiteLocation.coordinatesOf(item);
    if (point == null) return null;

    DiveSite? nearest;
    var nearestMeters = double.infinity;
    for (final site in existingSites) {
      final location = site.location;
      if (location == null) continue;
      final meters = distanceMeters(location, point);
      if (meters <= _siteProximityMeters && meters < nearestMeters) {
        nearest = site;
        nearestMeters = meters;
      }
    }
    return nearest;
  }

  Future<int> _importSites(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    Map<int, String> overrides,
    SiteRepository repository,
    String diverId,
    Map<String, DiveSite> idMapping,
    ImportProgressCallback? onProgress, {
    // Links a written site to its types and tags (issue #1765).
    Future<void> Function(Map<String, dynamic> siteData, String siteId)?
    restoreSiteChildren,
    ImportCancellationToken? cancelToken,
    List<String>? createdSiteIds,
  }) async {
    // For deselected sites (duplicates the user chose not to re-import),
    // resolve their UDDF IDs to existing database sites so that dives
    // referencing them still get linked correctly.
    //
    // The name lookup alone is not enough: ImportDuplicateChecker flags a site
    // as a duplicate on name OR on proximity, so a site suppressed by the
    // proximity arm carries a name that matches nothing here. Without the
    // coordinate fallback its dives import with no site and no location at
    // all, silently.
    final existingSites = await repository.getAllSites(diverId: diverId);
    final existingByName = <String, List<DiveSite>>{};
    final existingById = <String, DiveSite>{};
    for (final site in existingSites) {
      (existingByName[site.name.toLowerCase()] ??= []).add(site);
      existingById[site.id] = site;
    }
    for (var i = 0; i < items.length; i++) {
      if (selected.contains(i)) continue; // will be imported below
      if (overrides.containsKey(i)) continue; // will be overwritten below
      final uddfId = items[i]['uddfId'] as String?;
      if (uddfId == null) continue;
      final name = items[i]['name'] as String?;
      final namesakes = name == null
          ? null
          : existingByName[name.toLowerCase()];
      final existing = namesakes != null
          ? ImportSiteLocation.namesakeOf(items[i], namesakes)
          : _nearestExistingSite(existingSites, items[i]);
      if (existing != null) {
        idMapping[uddfId] = existing;
      }
    }

    final totalWork = selected.length + overrides.length;
    if (totalWork == 0) return 0;
    onProgress?.call(ImportPhase.sites, 0, totalWork);
    var count = 0;

    // Handle overwrite (replaceSource): update existing sites in place.
    //
    // Unlike the create path below, this builds the row from the EXISTING
    // entity via copyWith so fields absent from the import payload keep their
    // current values. Constructing a fresh DiveSite here would reset every
    // unmapped field to its constructor default -- notably isShared, city,
    // island, photoIds and conditions -- because updateSite writes the whole
    // column set, not just the fields the import happened to supply.
    for (final entry in overrides.entries) {
      if (cancelToken?.isCancelled ?? false) return count;
      final i = entry.key;
      final existingId = entry.value;
      if (i < 0 || i >= items.length) {
        _log.warning(
          'Site override index $i is out of range (${items.length} items); '
          'skipping',
        );
        continue;
      }
      // Names a nameless site from its coordinates rather than discarding it,
      // so no importer loses a location for want of a label (#2232).
      final siteData = ImportSiteLocation.named(items[i]);
      if (siteData == null) {
        _log.warning(
          'Site override at index $i has neither a name nor coordinates; '
          'skipping',
        );
        continue;
      }
      final name = siteData['name'] as String;

      final existing = existingById[existingId];
      if (existing == null) {
        _log.warning(
          'Site override at index $i targets unknown site $existingId; '
          'skipping',
        );
        continue;
      }

      final uddfId = siteData['uddfId'] as String?;
      final point = ImportSiteLocation.coordinatesOf(siteData);
      final lat = point?.latitude;
      final lon = point?.longitude;

      String? country = siteData['country'] as String?;
      String? region = siteData['region'] as String?;
      // The code that came with the country (issue #4426): the site's own,
      // or the geocoder's when it fills the country in.
      KnownCountryCode knownCode = (
        country: existing.country,
        code: existing.countryCode,
      );

      // Auto-lookup country/region if coordinates exist but fields are empty.
      if (lat != null && lon != null && (country == null || region == null)) {
        try {
          final geocodeResult = await LocationService.instance.reverseGeocode(
            lat,
            lon,
            languageCode: _placeNameLanguage,
          );
          if (country == null && geocodeResult.country != null) {
            knownCode = (
              country: geocodeResult.country,
              code: geocodeResult.countryCode,
            );
          }
          country ??= geocodeResult.country;
          region ??= geocodeResult.region;
        } catch (_) {
          // Geocoding is best-effort
        }
      }

      final difficultyStr = siteData['difficulty'] as String?;
      final difficulty = difficultyStr != null
          ? SiteDifficulty.fromString(difficultyStr)
          : null;

      // A replaced country re-reads its code, so the flag never stays on
      // the country it replaced; a kept one keeps the site's code.
      final countryCode = country == null
          ? existing.countryCode
          : countryCodeOnSave(country: country, known: knownCode);

      // Every argument is nullable and copyWith treats null as "keep the
      // existing value", so absent payload fields are preserved.
      final overwrittenSite = existing.copyWith(
        name: name,
        description: siteData['description'] as String?,
        location: (lat != null && lon != null) ? GeoPoint(lat, lon) : null,
        minDepth: siteData['minDepth'] as double?,
        maxDepth: siteData['maxDepth'] as double?,
        difficulty: difficulty,
        city: siteData['city'] as String?,
        island: siteData['island'] as String?,
        country: country,
        countryCode: countryCode,
        clearCountryCode: countryCode == null,
        region: region,
        rating: siteData['rating'] as double?,
        notes: siteData['notes'] as String?,
        hazards: siteData['hazards'] as String?,
        accessNotes: siteData['accessNotes'] as String?,
        mooringNumber: siteData['mooringNumber'] as String?,
        parkingInfo: siteData['parkingInfo'] as String?,
        address: siteData['address'] as String?,
        phone: siteData['phone'] as String?,
        email: siteData['email'] as String?,
        website: siteData['website'] as String?,
        openingHours: decodeOpeningHours(siteData['openingHours'] as String?),
        altitude: siteData['altitude'] as double?,
        // Null for an absent key, so the site keeps its own methods; a
        // decoded list (even an empty one) would replace them (#2054).
        entryMethods: _entryMethodsOrNull(siteData['entryMethod']),
        exitMethods: _entryMethodsOrNull(siteData['exitMethod']),
      );

      // Core fields and the importer-only metadata columns go out as one
      // UPDATE so a failure can't leave the row half-overwritten.
      final waterType = siteData['waterType'] as String?;
      final bodyOfWater = siteData['bodyOfWater'] as String?;
      final fileCatalogueId = _catalogueIdOf(siteData);
      final fileAnswers = _catalogueAnswersOf(siteData);
      await repository.updateSiteWithImportedMetadata(
        overwrittenSite,
        DiveSitesCompanion(
          waterType: waterType != null
              ? Value(waterType)
              : const Value.absent(),
          bodyOfWater: bodyOfWater != null
              ? Value(bodyOfWater)
              : const Value.absent(),
          // An ordinary update never writes the catalogue link, so it goes
          // through the patch: only onto a site that has none. A site
          // already linked keeps its own record.
          catalogueId: existing.catalogueId == null && fileCatalogueId != null
              ? Value(fileCatalogueId)
              : const Value.absent(),
          // The answers follow the same rule: a site that has settled
          // something keeps its own.
          catalogueAnswers:
              existing.catalogueAnswers.isEmpty && !fileAnswers.isEmpty
              ? Value(fileAnswers.encode())
              : const Value.absent(),
        ),
      );

      // With the water type written apart above, so a dive linked to it
      // can tell the site's from its own (issue #5040).
      if (uddfId != null) {
        idMapping[uddfId] = overwrittenSite.copyWith(
          waterType:
              WaterType.values.asNameMap()[waterType] ?? existing.waterType,
        );
      }
      if (_hasSiteChildData(siteData)) {
        await restoreSiteChildren?.call(siteData, overwrittenSite.id);
      }
      count++;
      onProgress?.call(ImportPhase.sites, count, totalWork);
    }

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      // Checked per site, ahead of its reverse geocode: that lookup is the
      // slow part of an import, and a cancel must not wait for all of them.
      if (cancelToken?.isCancelled ?? false) break;
      // Names a nameless site from its coordinates rather than discarding it.
      // The old skip took the coordinates with it and, because the site never
      // reached `idMapping`, un-linked every dive pointing at it (#2232).
      final siteData = ImportSiteLocation.named(items[i]);
      if (siteData == null) continue;
      final name = siteData['name'] as String;

      final uddfId = siteData['uddfId'] as String?;
      final point = ImportSiteLocation.coordinatesOf(siteData);
      final lat = point?.latitude;
      final lon = point?.longitude;

      String? country = siteData['country'] as String?;
      String? region = siteData['region'] as String?;
      // The geocoder's code when it fills the country in (issue #4426), so a
      // name the table cannot read ("Korea") still gets its flag.
      KnownCountryCode knownCode = (country: null, code: null);

      // Auto-lookup country/region if coordinates exist but fields are empty
      if (lat != null && lon != null && (country == null || region == null)) {
        try {
          final geocodeResult = await LocationService.instance.reverseGeocode(
            lat,
            lon,
            languageCode: _placeNameLanguage,
          );
          if (country == null && geocodeResult.country != null) {
            knownCode = (
              country: geocodeResult.country,
              code: geocodeResult.countryCode,
            );
          }
          country ??= geocodeResult.country;
          region ??= geocodeResult.region;
        } catch (_) {
          // Geocoding is best-effort
        }
      }

      // Parse difficulty enum
      final difficultyStr = siteData['difficulty'] as String?;
      final difficulty = difficultyStr != null
          ? SiteDifficulty.fromString(difficultyStr)
          : null;

      final newSite = DiveSite(
        id: _uuid.v4(),
        diverId: diverId,
        name: name,
        description: siteData['description'] as String? ?? '',
        location: (lat != null && lon != null) ? GeoPoint(lat, lon) : null,
        minDepth: siteData['minDepth'] as double?,
        maxDepth: siteData['maxDepth'] as double?,
        difficulty: difficulty,
        city: siteData['city'] as String?,
        island: siteData['island'] as String?,
        country: country,
        countryCode: countryCodeOnSave(country: country, known: knownCode),
        region: region,
        rating: siteData['rating'] as double?,
        notes: siteData['notes'] as String? ?? '',
        hazards: siteData['hazards'] as String?,
        accessNotes: siteData['accessNotes'] as String?,
        mooringNumber: siteData['mooringNumber'] as String?,
        parkingInfo: siteData['parkingInfo'] as String?,
        address: siteData['address'] as String?,
        phone: siteData['phone'] as String?,
        email: siteData['email'] as String?,
        website: siteData['website'] as String?,
        openingHours: decodeOpeningHours(siteData['openingHours'] as String?),
        altitude: siteData['altitude'] as double?,
        entryMethods: decodeEntryMethods(siteData['entryMethod'] as String?),
        // A site's typical way out (issue #2201); null means the
        // same as the entry, so an absent cell stays null.
        exitMethods: decodeEntryMethods(siteData['exitMethod'] as String?),
        // The built-in catalogue record the site was adopted from.
        catalogueId: _catalogueIdOf(siteData),
        catalogueAnswers: _catalogueAnswersOf(siteData),
      );

      final createdSite = await repository.createSite(newSite);
      createdSiteIds?.add(createdSite.id);

      // Write MacDive site metadata columns that don't flow through the
      // DiveSite domain entity. Only set columns when source provides a value.
      final waterType = siteData['waterType'] as String?;
      final bodyOfWater = siteData['bodyOfWater'] as String?;
      if (waterType != null || bodyOfWater != null) {
        await repository.applyImportedMetadata(
          createdSite.id,
          DiveSitesCompanion(
            waterType: waterType != null
                ? Value(waterType)
                : const Value.absent(),
            bodyOfWater: bodyOfWater != null
                ? Value(bodyOfWater)
                : const Value.absent(),
          ),
        );
      }

      // With the water type written apart above, so a dive linked to it
      // can tell the site's from its own (issue #5040).
      if (uddfId != null) {
        idMapping[uddfId] = createdSite.copyWith(
          waterType: WaterType.values.asNameMap()[waterType],
        );
      }
      if (_hasSiteChildData(siteData)) {
        await restoreSiteChildren?.call(siteData, createdSite.id);
      }
      count++;
      onProgress?.call(ImportPhase.sites, count, totalWork);
    }

    return count;
  }

  // -- Equipment Set import --

  /// Assembly template rows (issue #1487), carried on each parent item's
  /// map as `components`. The parent must have been selected and both
  /// ends must be in [equipmentIdMapping]; a row that would close a cycle
  /// is logged and skipped, never thrown, since one bad edge must not cost
  /// the logbook. Rows go in exported order so the appended sort_order
  /// matches.
  Future<int> _importComponents(
    List<Map<String, dynamic>> equipment,
    Set<int> selected,
    EquipmentComponentRepository repository,
    Map<String, String> equipmentIdMapping,
  ) async {
    var count = 0;
    for (final (index, item) in equipment.indexed) {
      if (!selected.contains(index)) continue;
      final parts = item['components'];
      if (parts is! List) continue;
      final parentId = equipmentIdMapping[item['uddfId']];
      if (parentId == null) continue;
      final sorted = [
        for (final p in parts)
          if (p is Map) p,
      ]..sort((a, b) => _sortOrderOf(a).compareTo(_sortOrderOf(b)));
      for (final part in sorted) {
        final componentId = equipmentIdMapping[part['componentRef']];
        if (componentId == null) continue;
        try {
          await repository.addComponent(
            parentId: parentId,
            componentId: componentId,
            // Untrusted input: a role that is not a string is dropped
            // rather than casting and aborting the whole import.
            role: part['role'] is String ? part['role'] as String : '',
          );
          count++;
        } on EquipmentComponentCycleException {
          _log.warning(
            'Skipped a component row under $parentId that would close a '
            'cycle',
          );
        }
      }
    }
    return count;
  }

  static int _sortOrderOf(Map<dynamic, dynamic> part) =>
      part['sortOrder'] is int ? part['sortOrder'] as int : 0;

  Future<int> _importEquipmentSets(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    EquipmentSetRepository repository,
    String diverId,
    Map<String, String> equipmentIdMapping,
    Map<String, String> setIdMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
  ) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.equipmentSets, 0, selected.length);
    var count = 0;
    // The sets a set includes are linked once every set exists (issue
    // #4525).
    final includedSets = <({EquipmentSet set, List<String> ids})>[];
    // Importing the same logbook again, say to pick up its photos, reuses a
    // set the diver already has rather than adding a second copy, but only
    // one that repeats it in full (see repeatedEquipmentSet, #5944).
    final existingSets = await repository.getAllSets(diverId: diverId);
    final existingById = {for (final set in existingSets) set.id: set};
    List<String> includedRefsOf(Map<String, dynamic> setData) => [
      if (setData['includedSetRefs'] case final List refs)
        ...refs.whereType<String>(),
    ];
    // The sets each handled set includes, by its uddfId.
    final includesByRef = <String, List<String>>{};
    // The app holds one level of nesting: a set that includes others cannot
    // be included itself. Dropping such a ref up front, rather than letting
    // the repository refuse the whole list, makes the stored includes the
    // same whatever order the file lists its sets in, so a re-import can
    // recognise them (#5944).
    bool includesNone(String ref, String id) =>
        (includesByRef[ref] ?? existingById[id]?.includedSetIds ?? const [])
            .isEmpty;
    // Each set after the sets it includes, so it is linked to and compared
    // with what those resolved to.
    final order = equipmentSetImportOrder(
      items,
      selected,
      includedRefsOf: includedRefsOf,
    );

    for (final i in order) {
      final setData = items[i];
      final name = setData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      // Map equipment item references to new IDs
      final itemRefsValue = setData['equipmentRefs'];
      final itemRefs = itemRefsValue is List
          ? itemRefsValue.whereType<String>().toList()
          : <String>[];
      // Each stored item once: a file can repeat a ref, and two refs can
      // resolve to one stored item, while a set holds an item only once
      // (its unique set/item key would fail the whole import, #5944).
      final mappedItemIds = <String>[
        ...{
          for (final oldRef in itemRefs)
            if (equipmentIdMapping.containsKey(oldRef))
              equipmentIdMapping[oldRef]!,
        },
      ];

      // A set left out of the import, or missing from the file, is dropped,
      // and a set named twice is included once (#5944).
      final includedIds = <String>[
        ...{
          for (final ref in includedRefsOf(setData))
            if (setIdMapping[ref] case final id? when includesNone(ref, id)) id,
        },
      ];
      final uddfId = setData['uddfId'] is String
          ? setData['uddfId'] as String
          : null;

      final repeated = repeatedEquipmentSet(
        existingSets,
        name: name,
        equipmentIds: mappedItemIds,
        includedSetIds: includedIds,
      );
      if (repeated != null) {
        if (uddfId != null) {
          setIdMapping[uddfId] = repeated.id;
          includesByRef[uddfId] = includedIds;
        }
        continue;
      }

      final newId = _uuid.v4();

      final equipmentSet = EquipmentSet(
        id: newId,
        diverId: diverId,
        name: name,
        description: setData['description'] as String? ?? '',
        equipmentIds: mappedItemIds,
        createdAt: now,
        updatedAt: now,
      );

      final created = await repository.createSet(equipmentSet);
      // Gear links on dives name the set they came from (issue #1487).
      if (uddfId != null) {
        setIdMapping[uddfId] = newId;
        includesByRef[uddfId] = includedIds;
      }
      if (includedIds.isNotEmpty) {
        includedSets.add((set: created, ids: includedIds));
      }
      count++;
      onProgress?.call(ImportPhase.equipmentSets, count, selected.length);
    }

    for (final (:set, :ids) in includedSets) {
      final included = [
        for (final id in ids)
          if (id != set.id) id,
      ];
      if (included.isEmpty) continue;
      try {
        await repository.updateSet(set.copyWith(includedSetIds: included));
      } on ArgumentError catch (e) {
        // Untrusted input: refs that nest deeper than the one level the app
        // allows were dropped above, but the repository can still refuse a
        // list. The set still lands, without those includes.
        _log.warning('Set "${set.name}": included sets not restored ($e)');
      }
    }

    return count;
  }

  // -- Course import --

  /// The entries of [preResolved] whose existing certification has no course
  /// yet, the only ones a new course can link without taking them from
  /// another.
  Future<Map<String, String>> _courselessCertifications(
    Map<String, String> preResolved,
    CertificationRepository repository,
  ) async {
    final courseless = <String, String>{};
    for (final MapEntry(key: ref, value: id) in preResolved.entries) {
      final existing = await repository.getCertificationById(id);
      if (existing != null && existing.courseId == null) courseless[ref] = id;
    }
    return courseless;
  }

  Future<int> _importCourses(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    CourseRepository repository,
    String diverId,
    Map<String, String> idMapping,
    Map<String, String> buddyIdMapping,
    Map<String, String> certIdMapping,
    DateTime now,
    ImportProgressCallback? onProgress,
    CertificationImportResolver certResolver, {
    required String? costCurrency,
  }) async {
    if (selected.isEmpty) return 0;
    onProgress?.call(ImportPhase.courses, 0, selected.length);
    var count = 0;

    for (var i = 0; i < items.length; i++) {
      if (!selected.contains(i)) continue;
      final courseData = items[i];
      final name = courseData['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final uddfId = courseData['uddfId'] as String?;
      final newId = _uuid.v4();

      final agency = await certResolver.agencyId(
        _certificationText(courseData['agency']),
      );

      // Map instructor buddy reference to new ID
      String? instructorId;
      final instructorRef = courseData['instructorRef'] as String?;
      if (instructorRef != null) {
        instructorId = buddyIdMapping[instructorRef];
      }

      final course = Course(
        id: newId,
        diverId: diverId,
        name: name,
        agency: agency,
        // A date wins over the marker, as for trips: a batch that folds an
        // export from before the course was dated with a later one has both.
        startDate:
            courseData['startDate'] as DateTime? ??
            (courseData[courseDatesNotSetKey] == true ? null : now),
        completionDate: courseData['completionDate'] as DateTime?,
        instructorId: instructorId,
        instructorName: courseData['instructorName'] as String?,
        instructorNumber: courseData['instructorNumber'] as String?,
        instructors: uddfCourseInstructors(
          courseData,
          courseId: newId,
          buddyIdMapping: buddyIdMapping,
          singleBuddyId: instructorId,
          now: now,
        ),
        location: courseData['location'] as String?,
        cost: asDoubleOrNull(courseData['cost']),
        costCurrency:
            statedCurrency(courseData['costCurrency']) ??
            (isPrice(courseData['cost']) ? costCurrency : null),
        notes: courseData['notes'] as String? ?? '',
        createdAt: now,
        updatedAt: now,
      );

      await repository.createCourse(course);
      if (uddfId != null) idMapping[uddfId] = newId;

      // The certifications this course earned (#2515). Certifications are
      // imported before courses, so certIdMapping is complete here; a file
      // from before #2515 carries only certificationRef.
      final certIds = [
        for (final ref in _refList(
          courseData['certificationRefs'],
          courseData['certificationRef'],
        ))
          ?certIdMapping[ref],
      ];
      if (certIds.isNotEmpty) {
        await repository.setCourseCertifications(newId, certIds);
      }
      count++;
      onProgress?.call(ImportPhase.courses, count, selected.length);
    }

    return count;
  }

  // -- Dive import --

  /// Group key for the computer a parsed dive names, matching the identity
  /// [DiveComputerRepository.findOrRegisterImportedComputer] dedupes on, so
  /// two spellings of one device share a single registration.
  ///
  /// Null when the source names no model, which is the signal to leave the
  /// dive unattributed rather than register a placeholder device.
  String? _importedComputerKey(Map<String, dynamic> diveData) => computerKeyFor(
    diveData['diveComputerModel'] as String?,
    diveData['diveComputerSerial'] as String?,
  );

  /// The `<source>` entries belonging to one parsed dive.
  ///
  /// Read from the dive's own map first, where the parser attaches them as
  /// `dataSources`: that is the only copy the import wizard keeps, because
  /// it rebuilds the result from entity lists and drops
  /// [dataSourcesByDiveRef] (#1735). The map is the fallback for a caller
  /// that builds a result by hand. This lives in one place so the restore,
  /// the GPS fallback and the computer registration cannot resolve a dive
  /// differently.
  static List<Map<String, dynamic>> _entriesForDive(
    Map<String, dynamic> diveData,
    Map<String, List<Map<String, dynamic>>> dataSourcesByDiveRef,
  ) {
    final carried = diveData['dataSources'];
    if (carried is List && carried.isNotEmpty) {
      return carried.cast<Map<String, dynamic>>();
    }
    return UddfImportResult.sourcesForDive(
      dataSourcesByDiveRef,
      diveData['sourceUuid'] as String?,
    );
  }

  /// Record each (computer, format) pair as one of the computer's
  /// connections (issue #3106). Bookkeeping, like the registration it
  /// follows: a failure is logged and the imported dives stand.
  Future<void> _recordFileConnections(
    DiveComputerConnectionRepository? repository,
    Set<(String, String)> used, {
    required DateTime usedAt,
  }) async {
    if (repository == null) return;
    for (final (computerId, format) in used) {
      try {
        await repository.recordConnection(
          computerId: computerId,
          kind: DiveComputerConnectionKind.file,
          detail: format,
          usedAt: usedAt,
        );
      } catch (e, stackTrace) {
        _log.error(
          'Could not record the $format connection for computer $computerId',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
  }

  /// The registration key for a model and serial pair.
  ///
  /// Shared so a restored `<source>` entry resolves its computer exactly the
  /// way a dive does. Serial wins when present, which is why this cannot be
  /// approximated as "model plus serial" at a second call site.
  static String? computerKeyFor(String? model, String? serial) {
    final normalizedModel = normalizeComputerIdentityPart(model);
    if (normalizedModel.isEmpty) return null;
    final normalizedSerial = normalizeComputerIdentityPart(serial);
    return normalizedSerial.isNotEmpty
        ? 'serial:$normalizedSerial'
        : 'model:$normalizedModel';
  }

  /// Register every distinct computer the selected dives name, returning the
  /// registry id for each [_importedComputerKey].
  ///
  /// Runs once per import rather than per dive so a hundred dives off one
  /// computer cost one registration lookup, not a hundred.
  ///
  /// Best-effort per device, mirroring `_relinkOrphanedRows`: attribution is
  /// cosmetic next to the dives themselves, so a registry failure degrades
  /// that one device to unattributed instead of costing the user the whole
  /// import. The dive still keeps its `dive_computer_model` snapshot, which
  /// is what the Details card renders.
  Future<Map<String, String>> _registerImportedComputers(
    List<Map<String, dynamic>> items,
    List<int> selected,
    String diverId,
    DiveComputerRepository? repository, {
    Map<String, List<Map<String, dynamic>>> dataSourcesByDiveRef = const {},
  }) async {
    if (repository == null) return const {};

    final idByKey = <String, String>{};

    Future<void> register({
      required String? model,
      String? manufacturer,
      String? serial,
      String? firmware,
    }) async {
      final key = computerKeyFor(model, serial);
      if (key == null || idByKey.containsKey(key)) return;
      try {
        final computer = await repository.findOrRegisterImportedComputer(
          model: model!,
          manufacturer: manufacturer,
          serialNumber: serial,
          firmwareVersion: firmware,
          diverId: diverId,
        );
        if (computer != null) idByKey[key] = computer.id;
      } catch (e, stackTrace) {
        _log.error(
          'Failed to register imported dive computer for "$key"; '
          'its dives stay unattributed',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }

    for (final i in selected) {
      final diveData = items[i];
      await register(
        model: diveData['diveComputerModel'] as String?,
        manufacturer: diveData['diveComputerManufacturer'] as String?,
        serial: diveData['diveComputerSerial'] as String?,
        firmware: diveData['diveComputerFirmware'] as String?,
      );
    }

    // A restored multi-source dive names computers its own snapshot cannot:
    // the dive carries only its primary computer's model and serial, so a
    // second computer would go unregistered and its restored source row would
    // lose the registry link. Registering from the entries too is what keeps
    // the restore lossless.
    //
    // Only the SELECTED dives' entries, matching the loop above. Ranging over
    // every ref in the file would register devices belonging to dives the
    // user chose not to import, leaving the registry listing computers that
    // own nothing.
    for (final i in selected) {
      for (final entry in _entriesForDive(items[i], dataSourcesByDiveRef)) {
        await register(
          model: entry['computerModel'] as String?,
          serial: entry['computerSerial'] as String?,
        );
      }
    }

    // The further computers a dive was worn with, so each source row they
    // become links to its own device (issue #2672).
    for (final i in selected) {
      for (final entry in AdditionalComputerWriter.entriesOf(items[i])) {
        await register(
          model: entry['diveComputerModel'] as String?,
          serial: entry['diveComputerSerial'] as String?,
          firmware: entry['diveComputerFirmware'] as String?,
        );
      }
    }

    return idByKey;
  }

  /// One companion per restored `<source>` entry.
  ///
  /// Exactly one row must end up primary. A hand-edited or malformed file
  /// could claim zero or several, and a dive with no primary source would
  /// break primary-source resolution for that dive permanently. The first
  /// entry claiming it wins; if none claims it, the first entry is promoted.
  ///
  /// Computers resolve through model and serial, NOT through the dump's
  /// `<link ref="computer_...">`: [computerIdByKey] is keyed by
  /// [computerKeyFor], and the exported computer id belongs to an id space
  /// this importer never uses.
  List<DiveDataSourcesCompanion> _restoredSourceCompanions({
    required List<Map<String, dynamic>> entries,
    required String diveId,
    required Map<String, String> computerIdByKey,
    required String? fallbackComputerId,
    required String? sourceFileName,
    required DateTime now,
  }) {
    var primaryIndex = entries.indexWhere((e) => e['isPrimary'] == true);
    if (primaryIndex < 0) primaryIndex = 0;

    return [
      for (var i = 0; i < entries.length; i++)
        _companionForEntry(
          entries[i],
          diveId: diveId,
          isPrimary: i == primaryIndex,
          computerId:
              computerIdByKey[computerKeyFor(
                entries[i]['computerModel'] as String?,
                entries[i]['computerSerial'] as String?,
              )] ??
              (i == primaryIndex ? fallbackComputerId : null),
          sourceFileName: sourceFileName,
          now: now,
        ),
    ];
  }

  DiveDataSourcesCompanion _companionForEntry(
    Map<String, dynamic> entry, {
    required String diveId,
    required bool isPrimary,
    required String? computerId,
    required String? sourceFileName,
    required DateTime now,
  }) {
    Value<T?> maybe<T>(String key) {
      final value = entry[key];
      return value == null ? const Value.absent() : Value(value as T);
    }

    return DiveDataSourcesCompanion(
      id: Value(_uuid.v4()),
      diveId: Value(diveId),
      isPrimary: Value(isPrimary),
      computerId: Value(computerId),
      computerModel: maybe<String>('computerModel'),
      computerSerial: maybe<String>('computerSerial'),
      sourceFormat: maybe<String>('sourceFormat'),
      sourceFileName: Value(
        entry['sourceFileName'] as String? ?? sourceFileName,
      ),
      sourceFileFormat: Value(entry['sourceFileFormat'] as String? ?? 'uddf'),
      sourceUuid: maybe<String>('sourceUuid'),
      rawData: maybe<Uint8List>('rawData'),
      rawFingerprint: maybe<Uint8List>('rawFingerprint'),
      descriptorVendor: maybe<String>('descriptorVendor'),
      descriptorProduct: maybe<String>('descriptorProduct'),
      descriptorModel: maybe<int>('descriptorModel'),
      libdivecomputerVersion: maybe<String>('libdivecomputerVersion'),
      mergeSourceSlot: maybe<int>('mergeSourceSlot'),
      timeOffsetSeconds: maybe<int>('timeOffsetSeconds'),
      maxDepth: maybe<double>('maxDepth'),
      avgDepth: maybe<double>('avgDepth'),
      duration: maybe<int>('duration'),
      waterTemp: maybe<double>('waterTemp'),
      entryLatitude: maybe<double>('entryLatitude'),
      entryLongitude: maybe<double>('entryLongitude'),
      exitLatitude: maybe<double>('exitLatitude'),
      exitLongitude: maybe<double>('exitLongitude'),
      entryTime: maybe<DateTime>('entryTime'),
      exitTime: maybe<DateTime>('exitTime'),
      maxAscentRate: maybe<double>('maxAscentRate'),
      maxDescentRate: maybe<double>('maxDescentRate'),
      surfaceInterval: maybe<int>('surfaceInterval'),
      cns: maybe<double>('cns'),
      otu: maybe<double>('otu'),
      decoAlgorithm: maybe<String>('decoAlgorithm'),
      gradientFactorLow: maybe<int>('gradientFactorLow'),
      gradientFactorHigh: maybe<int>('gradientFactorHigh'),
      lastParsedAt: maybe<DateTime>('lastParsedAt'),
      // The entry's own stamps, not the import clock. importedAt is shown as
      // "Imported" in the data sources panel, so taking `now` would relabel a
      // 2019 dive with the day of the restore.
      importedAt: Value(entry['importedAt'] as DateTime? ?? now),
      createdAt: Value(entry['createdAt'] as DateTime? ?? now),
    );
  }

  Future<_DiveImportResult> _importDives(
    List<Map<String, dynamic>> items,
    Set<int> selected,
    ImportRepositories repos,
    String diverId, {
    required Map<String, String> tripIdMapping,
    required Map<String, String> equipmentIdMapping,
    required Map<String, String> buddyIdMapping,
    required Map<String, String> diveCenterIdMapping,
    required Map<String, String> tagIdMapping,
    required Map<String, String> diveTypeIdMapping,
    required Map<String, DiveSite> siteIdMapping,
    required Map<String, String> courseIdMapping,
    Map<String, String> setIdMapping = const {},
    Map<String, String> roleIdMapping = const {},
    String? sourceFileName,
    ImportFormat? sourceFormat,
    Uint8List? sourceFileBytes,
    Map<String, ImportSourceFile> sourceFilesById = const {},
    bool retainSourceDiveNumbers = false,
    bool sourceHasTrips = false,
    required DateTime now,
    Map<String, List<Map<String, dynamic>>> dataSourcesByDiveRef = const {},
    ImportProgressCallback? onProgress,
    ImportCancellationToken? cancelToken,
  }) async {
    if (selected.isEmpty) return const _DiveImportResult(0, 0);
    onProgress?.call(ImportPhase.dives, 0, selected.length);
    var count = 0;
    var restoredDataSources = 0;
    final importedDiveIds = <String>[];
    final diveIdByIndex = <int, String>{};
    final diveIdBySourceUuid = <String, String>{};
    final inlineBuddyIds = <String>{};
    final ownsRole = <String, bool>{};
    Future<String?> localRoleId(String roleId) => _localRoleId(
      roleId,
      diverId,
      repos.diveRoleRepository,
      roleIdMapping,
      ownsRole,
    );

    // Sort selected indices by dateTime (oldest first) for sequential
    // numbering. An undated dive is stored at [now] further down, so it has
    // to sort as [now] here too: keying it as year zero handed the newest
    // row in the batch the lowest dive number (#239).
    final sortedSelected = selected.toList()
      ..sort((a, b) {
        final aTime = items[a]['dateTime'] as DateTime? ?? now;
        final bTime = items[b]['dateTime'] as DateTime? ?? now;
        final byTime = aTime.compareTo(bTime);
        // Dives sharing a timestamp keep the order the file lists them in.
        // List.sort makes no stability guarantee, so a tie left to it can
        // come out in any order, and a logbook of dives entered by hand
        // arrives with a whole day of them tied at midnight.
        return byTime != 0 ? byTime : a.compareTo(b);
      });

    // Auto-assign dive numbers starting from the next available number,
    // unless the user opted to retain source file numbering.
    var nextDiveNumber = retainSourceDiveNumbers
        ? null
        : await repos.diveRepository.getNextDiveNumber(diverId: diverId);

    // One instance for the run: its lookup cache collapses a batch of dives
    // at the same location into a single elevation request.
    final altitudeEnricher = DiveAltitudeEnricher();
    final additionalComputers = AdditionalComputerWriter(
      diveRepository: repos.diveRepository,
    );

    // Register the computers this batch names, once per distinct device,
    // before any dive is written. The filter, the statistics SQL, and "View
    // dives from this computer" all read the `dive_computers` registry
    // rather than the per-dive display snapshots, so without this a
    // file-only logbook shows a computer on every dive and still reports
    // "No dive computers registered" (#1288).
    final computerIdByKey = await _registerImportedComputers(
      items,
      sortedSelected,
      diverId,
      repos.diveComputerRepository,
      dataSourcesByDiveRef: dataSourcesByDiveRef,
    );

    // One stored row per source file, shared by every dive's
    // dive_data_sources row that came from it: a multi-dive logbook is one
    // file, and resync re-reads it and matches within it per dive anyway
    // (issue #478). A batch import carries one entry per picked file, so each
    // dive points at the row for the file it actually came from.
    final singleFileSource = sourceFileBytes != null && sourceFileName != null
        ? ImportSourceFile(
            fileName: sourceFileName,
            format: sourceFormat,
            readBytes: () async => sourceFileBytes,
          )
        : null;

    // Written on first use rather than up front, because only the
    // synthesised source row below names the stored row and a run can end
    // before writing one (a cancel, or an export whose <source> entries
    // define the rows instead); an unnamed row is just garbage for the
    // refcounted sweep to collect.
    //
    // Keyed by source file, so bytes are read one file at a time and let go
    // again -- a folder pick must never hold every raw buffer at once. A key
    // present with a null value is a file already tried and given up on.
    final storedIdByKey = <String, String?>{};
    Future<String?> storeImportedFileOnce(
      String key,
      ImportSourceFile source,
    ) async {
      if (storedIdByKey.containsKey(key)) return storedIdByKey[key];
      storedIdByKey[key] = null;
      // Storing bytes no parser can ever replay is pure disk cost, hence the
      // allowlist -- applied per file, since a batch can mix a CSV with a
      // UDDF.
      final format = source.format;
      if (format == null || !resyncableImportFormats.contains(format)) {
        return null;
      }
      try {
        storedIdByKey[key] = await _importedFiles.store(
          bytes: await source.readBytes(),
          fileName: source.fileName,
          now: now,
        );
      } catch (e, stackTrace) {
        // An optional enhancement to the import, never a precondition: a
        // full disk, an unreadable file, or a write that will not take costs
        // that file's dives their resync path, not the dives themselves, and
        // never the other files in the batch.
        _log.warning(
          'Could not store the imported file ${source.fileName}; '
          'the import continues without a resync path for it',
          error: e,
          stackTrace: stackTrace,
        );
      }
      return storedIdByKey[key];
    }

    // The trips the diver can see, read on the first dive placed by date.
    // Trips are imported before dives, so the file's own are here.
    List<Trip>? diverTrips;

    // Each (computer, file format) pair the selected dives came in through,
    // recorded once after the loop as a connection (issue #3106).
    final usedConnections = <(String, String)>{};

    for (final i in sortedSelected) {
      if (cancelToken?.isCancelled ?? false) break;

      final diveData = items[i];

      // Build profile (include setpoint/ppO2 sensor readings)
      final profileData = diveData['profile'] as List<Map<String, dynamic>>?;
      final profile =
          profileData?.map(profilePointFromImport).toList() ??
          <DiveProfilePoint>[];

      // Build tanks
      final tanks = _buildTanks(diveData);

      // Link to imported site
      DiveSite? linkedSite;
      final siteDataMap = diveData['site'] as Map<String, dynamic>?;
      if (siteDataMap != null) {
        final uddfSiteId = siteDataMap['uddfId'] as String?;
        if (uddfSiteId != null) linkedSite = siteIdMapping[uddfSiteId];
      }
      // Fallback: CSV imports store siteId directly on the dive map.
      if (linkedSite == null) {
        final directSiteId = diveData['siteId'] as String?;
        if (directSiteId != null) linkedSite = siteIdMapping[directSiteId];
      }

      // A dive reads its site's altitude and water type (issue #5040), and
      // an export writes them on the dive. A value equal to the linked
      // site's is that one coming back, not the dive's own.
      final importedAltitude = asDoubleOrNull(diveData['altitude']);
      final importedWaterType = _parseEnum(
        diveData['waterType'],
        WaterType.values,
      );

      // Link to the imported or pre-resolved trip
      String? linkedTripId;
      final tripRef = diveData['tripRef'] as String?;
      if (tripRef != null) linkedTripId = tripIdMapping[tripRef];

      // Link to the imported or pre-resolved dive center
      DiveCenter? linkedDiveCenter;
      final diveCenterRef = diveData['diveCenterRef'] as String?;
      if (diveCenterRef != null) {
        final newCenterId = diveCenterIdMapping[diveCenterRef];
        if (newCenterId != null) {
          linkedDiveCenter = await repos.diveCenterRepository.getDiveCenterById(
            newCenterId,
          );
        }
      }

      // Link to every imported course (#2515); older files carry one
      // courseRef.
      final linkedCourseIds = [
        for (final ref in _refList(
          diveData['courseRefs'],
          diveData['courseRef'],
        ))
          ?courseIdMapping[ref],
      ];

      // Link to imported equipment
      final linkedEquipment = await _resolveEquipmentRefs(
        diveData['equipmentRefs'],
        equipmentIdMapping,
        repos.equipmentRepository,
      );
      // Provenance for the rows that had it (issue #1487). A parent or set
      // that was not imported resolves to null, so the row lands loose
      // rather than dangling.
      final gearLinks = diveData['gearLinks'];
      final provenance = <GearProvenance>[
        if (gearLinks is List)
          for (final link in gearLinks)
            if (link is Map)
              if (equipmentIdMapping[link['itemRef']] case final String itemId)
                GearProvenance(
                  equipmentId: itemId,
                  viaEquipmentId: equipmentIdMapping[link['viaRef']],
                  viaSetId: setIdMapping[link['setRef']],
                ),
      ];

      // Parse sightings
      final sightings = _buildSightings(diveData);

      // Build DiveWeight objects from parsed weight data
      final diveId = _uuid.v4();
      final weightsData = diveData['weights'] as List<Map<String, dynamic>>?;
      final weights =
          weightsData
              ?.map(
                (w) => weightFromImportData(w, id: _uuid.v4(), diveId: diveId),
              )
              .toList() ??
          [];

      // Formats that report a single ballast total rather than a breakdown
      // (MacDive's ZWEIGHT, UDDF <leadquantity>, Shearwater Cloud) land here.
      // These used to be appended to the dive notes as "Weight used: N kg",
      // which left the Weights section empty and the value unusable for
      // weighting statistics (#912).
      if (weights.isEmpty) {
        final totalKg =
            asDoubleOrNull(diveData['weightUsed']) ??
            asDoubleOrNull(diveData['weightAmount']);
        if (totalKg != null && totalKg > 0) {
          weights.add(
            DiveWeight(
              id: _uuid.v4(),
              diveId: diveId,
              weightType:
                  _parseEnum(diveData['weightType'], WeightType.values) ??
                  WeightType.integrated,
              amountKg: totalKg,
            ),
          );
        }
      }

      final sourceDateTime = diveData['dateTime'] as DateTime?;
      final dateTime = sourceDateTime ?? now;
      // A dive with no trip joins the diver's trip whose dates cover it
      // (#2618). MacDive has no trips at all, so every trip the diver had
      // made showed 0 dives after a MacDive import. A file that has trips
      // leaves a dive out of them on purpose, so only a dive whose own trip
      // was not imported is placed by date there. An undated dive would be
      // placed by the import clock, so it is not placed at all.
      // A merged batch says per dive whether its own file had trips.
      final fileHasTrips =
          diveData[PayloadMerger.sourceHasTripsKey] as bool? ?? sourceHasTrips;
      // The rule is shared with the import review, which shows the trip
      // (#3022).
      if (sourceDateTime != null &&
          placesImportedDiveByDate(
            hasOwnTrip: linkedTripId != null,
            hasTripRef: tripRef != null,
            sourceHasTrips: fileHasTrips,
          )) {
        diverTrips ??= await repos.tripRepository.getAllTrips(diverId: diverId);
        linkedTripId = tripForDiveDate(sourceDateTime, diverTrips)?.id;
      }
      // CSV imports provide only 'duration' (used as bottomTime); fall back
      // to it for runtime so the total dive time is populated.
      final durationValue = diveData['duration'] as Duration?;
      final runtime = diveData['runtime'] as Duration? ?? durationValue;
      // Null leaves the profile-based auto-calculation below to derive it.
      final bottomTimeSeed = statedBottomTime(diveData);
      final parsedEntryTime = diveData['entryTime'] as DateTime?;
      final entryTime = parsedEntryTime ?? dateTime;
      // The runtime runs from the entry, which a filled dive's backup holds
      // apart from its planned start (issue #5702).
      final exitTime = runtime != null ? entryTime.add(runtime) : null;
      // Parser-emitted profile events; persisted as ProfileEvents after the
      // dive row is created. SSRF and DL7 fill `events`, the UDDF path fills
      // `profileEvents` (the app's own <profileevents> extension), the same
      // two keys the resync writer reads. A restore that read only the first
      // dropped every event a backup carried, annotations included (#4109).
      final eventMaps =
          ((diveData['events'] ?? diveData['profileEvents']) as List?)
              ?.cast<Map<String, dynamic>>();
      // A backup carries each event's own id (#4109). This dive is new, so an
      // id the log already holds is another dive's (the backup restored
      // twice): this copy takes a fresh one, and its Notes links follow.
      final freshEventIds = await _freshIdsForTakenEvents(
        eventMaps,
        repos.diveRepository,
      );
      final notes = renameAnnotationLinks(
        _notesWithUnlinkedSuit(diveData, linkedEquipment),
        freshEventIds,
      );
      final diveTypeIds = _resolveDiveTypeIds(
        (diveData['diveTypeIds'] as List?)?.cast<String>() ??
            [diveData['diveType'] as String? ?? 'recreational'],
        diveTypeIdMapping,
      );

      // Parse dive mode, planner flag, and favorite
      final diveMode =
          _parseEnum(diveData['diveMode'], DiveMode.values) ?? DiveMode.oc;
      final isPlanned = diveData['isPlanned'] as bool? ?? false;
      final isDraft = diveData['isDraft'] as bool? ?? false;
      // The diver's own roles (several since #1221), each as this diver's
      // copy of it. A custom role this diver lacks (its definition never
      // arrived) is dropped rather than kept as one this diver's role list
      // cannot resolve.
      final diverRoleValue = diveData['diverRoleIds'];
      final diverRoleIds = DiveRoleSet.normalize([
        if (diverRoleValue is List)
          for (final id in diverRoleValue.whereType<String>())
            if (id.isNotEmpty) ?await localRoleId(id),
      ]);
      final isFavorite = diveData['isFavorite'] as bool? ?? false;
      final excludedFromStats = diveData['excludedFromStats'] as bool? ?? false;
      final excludedFromGasStats =
          diveData['excludedFromGasStats'] as bool? ?? false;
      final recordingValidity =
          _parseEnum(
            diveData['recordingValidity'],
            DiveRecordingValidity.values,
          ) ??
          DiveRecordingValidity.valid;
      final gasSwitchesEdited = diveData['gasSwitchesEdited'] as bool? ?? false;
      // Read and written again, so damaged text marks nothing (issue #4909).
      final handSetFields = HandSetMarks.encode(
        HandSetMarks.decode(diveData['handSetFields'] as String?),
      );
      final mediaTimeOffsetSeconds =
          diveData['mediaTimeOffsetSeconds'] as int? ?? 0;

      // Build diluent gas mix (if present)
      final diluentO2 = diveData['diluentO2'] as double?;
      final diluentHe = diveData['diluentHe'] as double?;
      final diluentGas = (diluentO2 != null || diluentHe != null)
          ? GasMix(o2: diluentO2 ?? 21.0, he: diluentHe ?? 0.0)
          : null;

      // Build scrubber info (if present)
      final scrubberType = diveData['scrubberType'] as String?;
      final scrubberDur = diveData['scrubberDurationMinutes'] as int?;
      final scrubberRem = diveData['scrubberRemainingMinutes'] as int?;
      final scrubber = scrubberType != null
          ? ScrubberInfo(
              type: scrubberType,
              ratedMinutes: scrubberDur,
              remainingMinutes: scrubberRem,
            )
          : null;

      final diveName = (diveData['name'] as String?)?.trim();
      final gps = _diveGps(diveData, dataSourcesByDiveRef);
      // Every importer's range lands here (issue #3226): an unreadable one
      // (negative, inverted) from a hand-edited file imports as no range.
      final visibilityRange = VisibilityRange.tryParse(
        asDoubleOrNull(diveData['visibilityMinMeters']),
        asDoubleOrNull(diveData['visibilityMaxMeters']),
      );
      // Swell likewise (issue #5197); a height wins over a range, and an
      // unreadable one (negative, not finite) imports as no height.
      final swellHeight = readableSwellHeight(
        asDoubleOrNull(diveData['swellHeight']),
      );
      final swellRange = swellHeight != null
          ? null
          : MetreRange.tryParse(
              asDoubleOrNull(diveData['swellMinMeters']),
              asDoubleOrNull(diveData['swellMaxMeters']),
            );
      var dive = Dive(
        id: diveId,
        diverId: diverId,
        name: diveName != null && diveName.isNotEmpty ? diveName : null,
        diveNumber: nextDiveNumber != null
            ? nextDiveNumber++
            : diveData['diveNumber'] as int?,
        dateTime: dateTime,
        entryTime: entryTime,
        exitTime: exitTime,
        bottomTime: bottomTimeSeed,
        runtime: runtime,
        maxDepth: asDoubleOrNull(diveData['maxDepth']),
        avgDepth: asDoubleOrNull(diveData['avgDepth']),
        waterTemp: asDoubleOrNull(diveData['waterTemp']),
        airTemp: asDoubleOrNull(diveData['airTemp']),
        surfacePressure: asDoubleOrNull(diveData['surfacePressure']),
        surfaceInterval: diveData['surfaceInterval'] as Duration?,
        decoAlgorithm: diveData['decoAlgorithm'] as String?,
        gradientFactorLow: diveData['gradientFactorLow'] as int?,
        gradientFactorHigh: diveData['gradientFactorHigh'] as int?,
        // Dive-level tissue state the computer reported, as the parser
        // found it (a ComputerTissueSnapshot, or its JSON map or text).
        computerTissue: ComputerTissueSnapshot.from(diveData['computerTissue']),
        diveComputerModel: diveData['diveComputerModel'] as String?,
        diveComputerSerial: diveData['diveComputerSerial'] as String?,
        diveComputerFirmware: diveData['diveComputerFirmware'] as String?,
        buddy: diveData['buddy'] as String?,
        diveMaster: diveData['diveMaster'] as String?,
        // Every importer's rating lands here, so one off the 1 to 5 star
        // scale is fixed once for all of them (issue #4415).
        rating: DiveRatingScale.normalize(diveData['rating'] as int?),
        notes: notes,
        visibility: _parseEnum(diveData['visibility'], Visibility.values),
        visibilityMeters: diveData['visibilityMeters'] as double?,
        visibilityMinMeters: visibilityRange?.minM,
        visibilityMaxMeters: visibilityRange?.maxM,
        diveTypeIds: diveTypeIds,
        profile: profile,
        tanks: tanks,
        weights: weights,
        site: linkedSite,
        tripId: linkedTripId,
        diveCenter: linkedDiveCenter,
        gear: gearLinksFor(linkedEquipment, provenance),
        sightings: sightings,
        currentDirection: _parseEnum(
          diveData['currentDirection'],
          CurrentDirection.values,
        ),
        currentStrength: _parseEnum(
          diveData['currentStrength'],
          CurrentStrength.values,
        ),
        swellHeight: swellHeight,
        swellMinMeters: swellRange?.minM,
        swellMaxMeters: swellRange?.maxM,
        entryMethod: _parseEnum(diveData['entryMethod'], EntryMethod.values),
        exitMethod: _parseEnum(diveData['exitMethod'], EntryMethod.values),
        waterType: importedWaterType == linkedSite?.waterType
            ? null
            : importedWaterType,
        exposureProtection: _parseEnum(
          diveData['exposureProtection'],
          ExposureProtection.values,
        ),
        altitude: importedAltitude == linkedSite?.altitude
            ? null
            : importedAltitude,
        // Weather as the source recorded it. weatherSource marks an
        // Open-Meteo fetch, so it stays null unless the file says so, as
        // Submersion's own UDDF does with the code and fetch time (#5680).
        windSpeed: asDoubleOrNull(diveData['windSpeed']),
        windDirection: _parseEnum(
          diveData['windDirection'],
          CurrentDirection.values,
        ),
        cloudCover: _parseEnum(diveData['cloudCover'], CloudCover.values),
        precipitation: _parseEnum(
          diveData['precipitation'],
          Precipitation.values,
        ),
        weatherConditions: _weatherConditions(diveData['weatherConditions']),
        humidity: asDoubleOrNull(diveData['humidity']),
        weatherDescription: _nonBlankString(diveData['weatherDescription']),
        weatherCode: switch (diveData['weatherCode']) {
          final int code => code,
          _ => null,
        },
        weatherSource: _parseEnum(
          diveData['weatherSource'],
          WeatherSource.values,
        ),
        weatherFetchedAt: switch (diveData['weatherFetchedAt']) {
          final DateTime at => at,
          _ => null,
        },
        customFields: _customFields(diveData['customFields']),
        // Entry/exit GPS, so file-imported dives become eligible for the
        // existing site matcher.
        entryLocation: gps.entry,
        exitLocation: gps.exit,
        // Dive mode and rebreather fields
        diveMode: diveMode,
        isPlanned: isPlanned,
        isDraft: isDraft,
        diverRoleIds: diverRoleIds,
        isFavorite: isFavorite,
        excludedFromStats: excludedFromStats,
        excludedFromGasStats: excludedFromGasStats,
        recordingValidity: recordingValidity,
        gasSwitchesEdited: gasSwitchesEdited,
        handSetFields: handSetFields,
        mediaTimeOffsetSeconds: mediaTimeOffsetSeconds,
        courseIds: linkedCourseIds,
        setpointLow: asDoubleOrNull(diveData['setpointLow']),
        setpointHigh: asDoubleOrNull(diveData['setpointHigh']),
        setpointDeco: asDoubleOrNull(diveData['setpointDeco']),
        scrType: diveData['scrType'] as ScrType?,
        scrInjectionRate: asDoubleOrNull(diveData['scrInjectionRate']),
        scrAdditionRatio: asDoubleOrNull(diveData['scrAdditionRatio']),
        scrOrificeSize: diveData['scrOrificeSize'] as String?,
        assumedVo2: asDoubleOrNull(diveData['assumedVo2']),
        diluentGas: diluentGas,
        loopO2Min: asDoubleOrNull(diveData['loopO2Min']),
        loopO2Max: asDoubleOrNull(diveData['loopO2Max']),
        loopO2Avg: asDoubleOrNull(diveData['loopO2Avg']),
        loopVolume: asDoubleOrNull(diveData['loopVolume']),
        scrubber: scrubber,
      );

      // Auto-calculate bottom time from profile if not set
      if (dive.bottomTime == null && dive.profile.isNotEmpty) {
        final calculatedBottomTime = dive.calculateBottomTimeFromProfile();
        if (calculatedBottomTime != null) {
          dive = dive.copyWith(bottomTime: calculatedBottomTime);
        }
      }
      // If bottom time still could not be derived (no profile, or a profile the
      // heuristic could not resolve), fall back to the source duration so the
      // field is not left empty for minimal imports such as CSV.
      if (dive.bottomTime == null && durationValue != null) {
        dive = dive.copyWith(bottomTime: durationValue);
      }

      // A backup of a dive several sources recorded carries each recording
      // apart (issue #3965). The merged samples still derive the bottom time
      // above, but stored too they would hand the primary source everyone's
      // readings, so the series are written below once their sources exist.
      final sourceEntries = _entriesForDive(diveData, dataSourcesByDiveRef);
      final perSourceProfiles = sourceEntries.isEmpty
          ? const <RestoredProfileSeries>[]
          : restoredProfileSeries(diveData);

      await repos.diveRepository.createDive(
        perSourceProfiles.isEmpty ? dive : dive.copyWith(profile: const []),
      );

      // Sightings are a child row, not a column: createDive writes the dive
      // and its tanks, weights, custom fields and gear, and nothing else
      // persists Dive.sightings. Without this the marine life a source
      // carried is built, attached to the entity, and then dropped.
      await _importSightings(
        diveData,
        dive.id,
        repos,
        // A time past the dive is dropped, as the editor would not take it
        // (issue #5092); the merged profile, whichever series are stored.
        maxSeenAtSeconds: sightingTimeMaxSeconds(dive, dive.profile),
      );

      // createDive's companion deliberately omits computer_id, so attribution
      // has to be an explicit second write (#1288).
      final computerKey = _importedComputerKey(diveData);
      final computerId = computerKey == null
          ? null
          : computerIdByKey[computerKey];
      if (computerId != null) {
        // Best-effort for the same reason as the registration above, and more
        // pressingly: the dive is already committed, so throwing here would
        // abort the loop and leave a half-imported logbook behind.
        //
        // The provenance row below is still stamped on failure, deliberately.
        // The #1064 data repair adopts dives.computer_id from exactly that
        // column, so leaving it is what recovers the attribution when the
        // import ends; clearing it for symmetry would discard the recovery.
        try {
          await repos.diveComputerRepository?.attributeDiveToComputer(
            diveId: diveId,
            computerId: computerId,
          );
        } catch (e, stackTrace) {
          _log.error(
            'Failed to attribute imported dive $diveId to computer '
            '$computerId; the data source keeps the link, so the repairs at '
            'the end of the import will adopt it',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }

      final defaultSetId = await DiveEquipmentDefaulter()
          .applySetForImportedDive(dive);
      await ChecklistDiveLinker().applyForImportedDive(dive);
      await altitudeEnricher.applyForImportedDive(dive);
      // After the defaulter, never before: the defaulter bails on a dive
      // that already has equipment, so linking first would suppress the
      // diver's default and geofenced sets.
      await DiveComputerGearLinker().linkComputerGearForDive(diveId: dive.id);
      // Apply every equipment set that lists this computer as a member
      // (issue #1020). Additive, independent of the defaulter above.
      final computerSetIds = await EquipmentSetForComputerLinker()
          .linkComputerSets(diveId: dive.id);
      // What those sets carry besides gear (issue #4525): weights only
      // where the dive has none, and never a cylinder beside its own.
      await DiveSetBundleApplier().applyTagged(
        diveId: dive.id,
        leadSetId: defaultSetId,
        alsoSetIds: computerSetIds,
        retagAbsorbed: true,
      );
      importedDiveIds.add(diveId);
      diveIdByIndex[i] = diveId;
      final sourceUuid = diveData['sourceUuid'];
      if (sourceUuid is String) diveIdBySourceUuid[sourceUuid] = diveId;

      // Write MacDive dive metadata columns that don't flow through the Dive
      // domain entity. Also plug `weather` into the existing weatherDescription
      // column (it wasn't being populated for UDDF imports), and the CNS and
      // OTU the computer reported, which have no Dive field either; the
      // source row below keeps its own copy of the end values, as a download
      // does (issue #2555). Only issue the UPDATE when at least one value is
      // present to avoid a no-op write.
      final boatName = diveData['boatName'] as String?;
      final boatCaptain = diveData['boatCaptain'] as String?;
      final diveOperator = diveData['diveOperator'] as String?;
      final surfaceConditions = diveData['surfaceConditions'] as String?;
      final weather = diveData['weather'] as String?;
      final cnsStart = asDoubleOrNull(diveData['cnsStart']);
      final cnsEnd = asDoubleOrNull(diveData['cnsEnd']);
      final otu = asDoubleOrNull(diveData['otu']);
      if (boatName != null ||
          boatCaptain != null ||
          diveOperator != null ||
          surfaceConditions != null ||
          weather != null ||
          cnsStart != null ||
          cnsEnd != null ||
          otu != null) {
        await repos.diveRepository.applyImportedMetadata(
          diveId,
          DivesCompanion(
            boatName: boatName != null ? Value(boatName) : const Value.absent(),
            boatCaptain: boatCaptain != null
                ? Value(boatCaptain)
                : const Value.absent(),
            diveOperator: diveOperator != null
                ? Value(diveOperator)
                : const Value.absent(),
            surfaceConditions: surfaceConditions != null
                ? Value(surfaceConditions)
                : const Value.absent(),
            weatherDescription: weather != null
                ? Value(weather)
                : const Value.absent(),
            cnsStart: cnsStart != null ? Value(cnsStart) : const Value.absent(),
            cnsEnd: cnsEnd != null ? Value(cnsEnd) : const Value.absent(),
            otu: otu != null ? Value(otu) : const Value.absent(),
          ),
        );
      }

      // A backup says which source recorded each pressure series of a dive
      // several sources recorded (issue #2492), and keeps any series its
      // waypoints cannot hold (issue #3917). Those series are written once
      // the source rows exist, below, in place of the waypoint pressures,
      // which hold only the series the app drew, on the depth clock.
      final perSourceSeries = restoredTankPressureSeries(diveData, [
        for (final tank in tanks) tank.id,
      ]);

      // Store per-tank pressure data
      if (profileData != null && tanks.isNotEmpty && perSourceSeries.isEmpty) {
        await _storeTankPressures(
          profileData,
          tanks,
          diveId,
          repos.tankPressureRepository,
        );
      }

      // Link buddies to dive
      final linkedIds = await _linkBuddiesToDive(
        diveData,
        diveId,
        diverId,
        buddyIdMapping,
        repos.buddyRepository,
        localRoleId: localRoleId,
      );
      inlineBuddyIds.addAll(linkedIds);

      // Link tags to dive
      await _linkTagsToDive(
        diveData,
        diveId,
        tagIdMapping,
        repos.tagRepository,
      );

      // Provenance. A dive that arrived with <source> entries has its source
      // rows defined by them, so the synthesised row below is NOT written:
      // writing both would leave the dive with one more source than it was
      // exported with. A dive with no entries keeps today's behaviour
      // exactly, which is every foreign UDDF file and every older export.

      // Which file this dive came from. A merged batch payload stamps every
      // item with `_sourceFileId`; the display name it also carries is not a
      // key, because two files picked from different folders can share a
      // basename and one file's stored copy must never be attached to
      // another file's dives. An unstamped dive is the single-file flow.
      final sourceFileId = diveData['_sourceFileId'] as String?;
      final source = sourceFileId != null
          ? sourceFilesById[sourceFileId]
          : singleFileSource;
      final diveSourceFileName = source?.fileName ?? sourceFileName;
      final diveSourceFormat = source?.format ?? sourceFormat;

      // Whose dive this is in a multi-diver logbook, so a resync replays
      // this diver's copy of a shared buddy dive and not another's (#1921).
      // Stored as the file itself emits it: the resync re-parses the one
      // stored file with no batch merger in between.
      final diverKey = diveData[SourceDiver.mapKey] as String?;
      final sourceDiverKey = diverKey != null && sourceFileId != null
          ? SourceDiver.unqualifyForFile(diverKey, sourceFileId)
          : diverKey;

      var sourceIdByOrdinal = const <int, String>{};
      var computerIdByOrdinal = const <int, String?>{};
      if (sourceEntries.isEmpty) {
        final dataSourceId = _uuid.v4();
        // A raw log this device could not decode goes where a download's
        // does, so Re-parse dives finds it elsewhere (issue #4165).
        final undecoded = UndecodedDiveLog.from(
          diveData[UndecodedDiveLog.mapKey],
        );

        await repos.diveRepository.saveComputerReading(
          DiveDataSourcesCompanion(
            id: Value(dataSourceId),
            diveId: Value(diveId),
            isPrimary: const Value(true),
            computerId: Value(computerId),
            computerModel: Value(diveData['diveComputerModel'] as String?),
            computerSerial: Value(diveData['diveComputerSerial'] as String?),
            sourceFileName: Value(diveSourceFileName),
            sourceFileFormat: Value(diveSourceFormat?.name ?? 'uddf'),
            importedFileId: Value(
              source == null
                  ? null
                  : await storeImportedFileOnce(
                      sourceFileId ?? _singleSourceKey,
                      source,
                    ),
            ),
            sourceUuid: Value(diveData['sourceUuid'] as String?),
            sourceDiverKey: Value(sourceDiverKey),
            rawData: Value(undecoded?.bytes),
            descriptorVendor: Value(undecoded?.computer.vendor),
            descriptorProduct: Value(undecoded?.computer.product),
            descriptorModel: Value(undecoded?.computer.model),
            maxDepth: Value(asDoubleOrNull(diveData['maxDepth'])),
            avgDepth: Value(asDoubleOrNull(diveData['avgDepth'])),
            // The runtime the file reports; bottom time is derived and never
            // stored in its place (issue #2421).
            duration: Value(dive.runtime?.inSeconds),
            waterTemp: Value(asDoubleOrNull(diveData['waterTemp'])),
            entryTime: Value(dive.entryTime),
            exitTime: Value(dive.exitTime),
            cns: Value(asDoubleOrNull(diveData['cnsEnd'])),
            otu: Value(asDoubleOrNull(diveData['otu'])),
            decoAlgorithm: Value(diveData['decoAlgorithm'] as String?),
            gradientFactorLow: Value(diveData['gradientFactorLow'] as int?),
            gradientFactorHigh: Value(diveData['gradientFactorHigh'] as int?),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
        // The dive's cylinders are the file's, every one just written, so
        // a resync adds one a parser fix finds (issue #5520). A restore of
        // a backup's sources (below) is left unaccounted unless the backup
        // carries the dive's record: the dive may have had cylinders removed
        // before the record existed.
        await repos.diveRepository.recordCylindersAccounted(
          diveId,
          dataSourceId,
        );
        // With no <source> entries nothing in the file names a source, so
        // a backup's exact series are the row's above.
        if (perSourceSeries.isNotEmpty) {
          await repos.tankPressureRepository.insertTankSeries(diveId, [
            for (final s in perSourceSeries)
              (
                tankId: s.tankId,
                sourceId: dataSourceId,
                computerId: null,
                samples: s.samples,
              ),
          ]);
        }
        // The pressure series were written before their source row existed
        // (issue #2440): attribute them now, so a later consolidation keeps
        // them apart from another source's series of the same cylinder.
        await repos.tankPressureRepository.stampSourceWhereNull(
          diveId,
          dataSourceId,
        );
      } else {
        // One insert for the whole batch, so the profile-adoption rule sees
        // the dive's real source count rather than a half-written dive.
        final restored = _restoredSourceCompanions(
          entries: sourceEntries,
          diveId: diveId,
          computerIdByKey: computerIdByKey,
          fallbackComputerId: computerId,
          sourceFileName: diveSourceFileName,
          now: now,
        );
        try {
          await repos.diveRepository.saveComputerReadings(restored);
        } catch (_) {
          if (perSourceProfiles.isNotEmpty) {
            await _keepMergedSamples(repos.diveRepository, diveId, profile);
          }
          rethrow;
        }
        restoredDataSources += sourceEntries.length;
        // Each series under the restored row of the <source> that recorded
        // it, and the computer of the one its computer recorded; a series
        // that named neither keeps neither. The companions are built in
        // entry order, so entry i is restored as row i.
        sourceIdByOrdinal = {
          for (var i = 0; i < sourceEntries.length; i++)
            if (sourceEntries[i]['ordinal'] case final int ordinal)
              ordinal: restored[i].id.value,
        };
        computerIdByOrdinal = {
          for (var i = 0; i < sourceEntries.length; i++)
            if (sourceEntries[i]['ordinal'] case final int ordinal)
              ordinal: restored[i].computerId.value,
        };
        if (perSourceSeries.isNotEmpty) {
          await repos.tankPressureRepository.insertTankSeries(diveId, [
            for (final s in perSourceSeries)
              (
                tankId: s.tankId,
                sourceId: sourceIdByOrdinal[s.sourceOrdinal],
                computerId: computerIdByOrdinal[s.computerOrdinal],
                samples: s.samples,
              ),
          ]);
        }
        // Each depth series under its source, as the tank series above. A
        // diver's edit stays an edit, so a re-parse keeps it rather than
        // replacing it as the computer's recording; a file that marks none
        // restores as it always has.
        if (perSourceProfiles.isNotEmpty) {
          try {
            if (perSourceProfiles.any((s) => s.isEdit != null)) {
              await repos.diveRepository.restoreProfileSeries(diveId, [
                for (final s in perSourceProfiles)
                  (
                    sourceId: sourceIdByOrdinal[s.sourceOrdinal],
                    computerId: computerIdByOrdinal[s.computerOrdinal],
                    isPrimary: s.isPrimary,
                    isEdit: s.isEdit,
                    samples: s.samples,
                  ),
              ]);
            } else {
              await repos.diveRepository.restoreSourceProfiles(diveId, [
                for (final s in perSourceProfiles)
                  (
                    sourceId: sourceIdByOrdinal[s.sourceOrdinal],
                    computerId: computerIdByOrdinal[s.computerOrdinal],
                    isPrimary: s.isPrimary,
                    samples: s.samples,
                  ),
              ]);
            }
          } catch (e, stackTrace) {
            _log.error(
              'Failed to restore the source profiles of dive $diveId; '
              'it keeps its merged samples',
              error: e,
              stackTrace: stackTrace,
            );
            await _keepMergedSamples(repos.diveRepository, diveId, profile);
          }
        }
        // Each tank row under its own source and computer (#2716).
        final tankLinks = restoredTankAttribution(
          diveData,
          tanks,
          sourceIdByOrdinal: sourceIdByOrdinal,
          computerIdByOrdinal: computerIdByOrdinal,
        );
        if (tankLinks.isNotEmpty) {
          await repos.diveRepository.restoreTankAttribution(tankLinks);
        }
        // Only a single restored source owns the series unambiguously; with
        // several, nothing in the file says which recorded them.
        if (restored.length == 1 && restored.single.id.present) {
          await repos.tankPressureRepository.stampSourceWhereNull(
            diveId,
            restored.single.id.value,
          );
        }
      }

      // After the source rows, never before: a switch names its computer by
      // the ordinal of a <source>, which only they resolve (issue #3966).
      final switches = importedGasSwitches(
        diveData,
        diveId: diveId,
        tanks: tanks,
        computerIdByOrdinal: computerIdByOrdinal,
        now: now,
        diveStart: profile.isEmpty
            ? 0
            : profile.map((p) => p.timestamp).reduce(math.min),
        onLoop: dive.isRebreather,
        switchesEdited: gasSwitchesEdited,
      );
      if (switches.isNotEmpty) {
        await repos.diveRepository.insertGasSwitches(switches);
      }

      // The cylinders the diver removed (issue #5520), under the restored
      // sources and computers, so a re-parse leaves them removed rather
      // than pairing one onto a cylinder the diver added at its order.
      final removedCylinders = restoredRemovedCylinders(
        diveData['removedCylinders'],
        sourceIdByOrdinal: sourceIdByOrdinal,
        computerIdByOrdinal: computerIdByOrdinal,
      );
      if (removedCylinders != null) {
        await writeRestoredRemovedCylinders(
          diveId,
          removedCylinders,
          now: now.millisecondsSinceEpoch,
        );
      }

      // Persist profile events emitted by the parser, converted by the same
      // mapper the resync writer uses; the types it does not know are skipped
      // with a log line. After the source rows, as the switches above: an
      // event names its computer by the ordinal of a <source>.
      if (eventMaps != null && eventMaps.isNotEmpty) {
        final events = profileEventsFromParsed(
          diveId: diveId,
          eventMaps: [
            for (final map in eventMaps)
              {
                ...map,
                'id': ?freshEventIds[map['id']],
                'computerId': ?computerIdByOrdinal[map['computerOrdinal']],
              },
          ],
          now: now,
          onSkipped: _log.warning,
        );
        // A failure here must not leave the dive half imported: the events
        // are a detail of it, not the dive.
        try {
          if (events.isNotEmpty) {
            await repos.diveRepository.insertProfileEvents(events);
          }
        } catch (e, stackTrace) {
          _log.error(
            'Failed to import the profile events of dive $diveId; the dive '
            'itself is kept',
            error: e,
            stackTrace: stackTrace,
          );
        }
      }

      // Every further computer the dive was worn with (issue #2672). After
      // the primary source, never before: that row adopts the dive's
      // unattributed samples only while it is the dive's sole source.
      await additionalComputers.write(
        computers: AdditionalComputerWriter.entriesOf(diveData),
        diveId: diveId,
        entryTime: dive.entryTime,
        tankIds: [for (final tank in tanks) tank.id],
        usedComputerIds: {?computerId},
        computerIdFor: (entry) =>
            computerIdByKey[computerKeyFor(
              entry['diveComputerModel'] as String?,
              entry['diveComputerSerial'] as String?,
            )],
        sourceFileName: diveSourceFileName,
        sourceFileFormat: diveSourceFormat?.name ?? 'uddf',
        now: now,
        onSkippedEvent: _log.warning,
        onComputerWritten: (id) =>
            usedConnections.add((id, diveSourceFormat?.name ?? 'uddf')),
      );

      if (computerId != null) {
        usedConnections.add((computerId, diveSourceFormat?.name ?? 'uddf'));
      }

      count++;
      onProgress?.call(ImportPhase.dives, count, selected.length);
    }

    await _recordFileConnections(
      repos.diveComputerConnectionRepository,
      usedConnections,
      usedAt: now,
    );

    // A transmitter serial the file brings in gets its Transmitter item and
    // joins its dives (issue #3676), and one the diver has already set up
    // arrives configured, filling what the file left empty (issue #4388),
    // as a download's does.
    await settleTransmittersForDives(importedDiveIds);

    // A backup taken after a fill can hold a filled dive's planned start
    // (issue #5702); its sources are back by now.
    await repairImportedDiveStarts(importedDiveIds);

    return _DiveImportResult(
      count,
      inlineBuddyIds.length,
      importedDiveIds,
      diveIdByIndex,
      restoredDataSources,
      diveIdBySourceUuid,
    );
  }

  // -- Dive helper methods --

  /// Stores a dive's merged samples after its per-source series could not be
  /// (issue #3965). createDive left them out for those series, so without
  /// this the dive has no profile at all.
  ///
  /// Best-effort: a throw here would abort the rest of the import over a dive
  /// that is already stored, so a failure is logged and the import carries on.
  Future<void> _keepMergedSamples(
    DiveRepository dives,
    String diveId,
    List<DiveProfilePoint> profile,
  ) async {
    if (profile.isEmpty) return;
    try {
      await dives.restoreSourceProfiles(diveId, [
        (
          sourceId: null,
          computerId: null,
          isPrimary: true,
          samples: [for (final point in profile) profileSampleFromPoint(point)],
        ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to store the merged samples of dive $diveId',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  GeoPoint? _geoPoint(dynamic lat, dynamic lng) {
    final latVal = asDoubleOrNull(lat);
    final lngVal = asDoubleOrNull(lng);
    if (latVal == null || lngVal == null) return null;
    return GeoPoint(latVal, lngVal);
  }

  /// The entry and exit fixes to store on an imported dive.
  ///
  /// The dive's own coordinates win, and win as a pair: a dive that carries
  /// either fix is restored exactly as it was, so it never gains an exit
  /// borrowed from a source that the diver's dive row did not have.
  ///
  /// Only a dive carrying no fix at all falls back to its `<source>` entries,
  /// primary first, then file order. That is the only place a Submersion
  /// backup written before #1735 kept GPS, so without it restoring one of
  /// those drops every Surface GPS card. Foreign files carry no `<source>`
  /// entries, so for them this is exactly the dive's own coordinates.
  ({GeoPoint? entry, GeoPoint? exit}) _diveGps(
    Map<String, dynamic> diveData,
    Map<String, List<Map<String, dynamic>>> dataSourcesByDiveRef,
  ) {
    final entry = _geoPoint(diveData['latitude'], diveData['longitude']);
    final exit = _geoPoint(diveData['exitLatitude'], diveData['exitLongitude']);
    if (entry != null || exit != null) return (entry: entry, exit: exit);

    final sources = _entriesForDive(diveData, dataSourcesByDiveRef);
    final primaryFirst = [
      ...sources.where((s) => s['isPrimary'] == true),
      ...sources.where((s) => s['isPrimary'] != true),
    ];
    for (final source in primaryFirst) {
      final sourceEntry = _sourceFix(
        source['entryLatitude'],
        source['entryLongitude'],
      );
      final sourceExit = _sourceFix(
        source['exitLatitude'],
        source['exitLongitude'],
      );
      if (sourceEntry != null || sourceExit != null) {
        return (entry: sourceEntry, exit: sourceExit);
      }
    }
    return (entry: null, exit: null);
  }

  /// A `<source>` coordinate pair as a fix, or null unless it is finite and
  /// on the globe. The source parser keeps whatever `double.tryParse`
  /// accepts, NaN included, and one bad source must not hide a good one.
  GeoPoint? _sourceFix(dynamic lat, dynamic lng) {
    final fix = _geoPoint(lat, lng);
    if (fix == null ||
        !fix.latitude.isFinite ||
        !fix.longitude.isFinite ||
        fix.latitude.abs() > 90 ||
        fix.longitude.abs() > 180) {
      return null;
    }
    return fix;
  }

  List<DiveTank> _buildTanks(Map<String, dynamic> diveData) {
    final tanksData = diveData['tanks'] as List<Map<String, dynamic>>?;
    if (tanksData != null && tanksData.isNotEmpty) {
      final processedTanks = _applyDefaultTankToImports
          ? applyTankDefaultsToList(
              tanksData,
              defaultPreset: _defaultTankPreset,
              defaultStartPressure: _defaultStartPressure,
            )
          : tanksData;
      return processedTanks.indexed.map((entry) {
        final (index, t) = entry;
        TankMaterial? material;
        final materialValue = t['material'];
        if (materialValue is TankMaterial) {
          material = materialValue;
        } else if (materialValue is String) {
          material = _parseEnumValue(materialValue, TankMaterial.values);
        }

        TankRole role;
        final roleValue = t['role'];
        if (roleValue is TankRole) {
          role = roleValue;
        } else if (roleValue is String) {
          role =
              _parseEnumValue(roleValue, TankRole.values) ?? TankRole.backGas;
        } else {
          role = TankRole.backGas;
        }

        return DiveTank(
          id: _uuid.v4(),
          name: t['name'] as String?,
          presetName: t['presetName'] as String?,
          volume: t['volume'] as double?,
          startPressure: (t['startPressure'] as num?)?.toDouble(),
          endPressure: (t['endPressure'] as num?)?.toDouble(),
          workingPressure: (t['workingPressure'] as num?)?.toDouble(),
          gasMix: t['gasMix'] as GasMix? ?? const GasMix(),
          material: material,
          role: role,
          // A role the parser read off a transmitter's name, which the
          // registry and the bailout check may still correct (#2595, #5933).
          roleSource: TankRoleSource.fromName(t['roleSource'] as String?),
          // The file's own order, else its position, as resync stores it
          // (issue #4347): every cylinder at 0 left their order arbitrary.
          order: t['order'] as int? ?? index,
          transmitterSerial: t['transmitterSerial'] as String?,
          // Which of its computer's cylinders this is, as the backup wrote
          // it; the computer itself is restored with the source rows.
          sourceTankIndex: t['sourceTankIndex'] as int?,
          // How long the source log says the tank was breathed (MacDive,
          // issue #1496).
          usageDuration: t['usageDuration'] as Duration?,
          // Read and written again, so damaged text marks nothing (issue
          // #5057).
          handSetFields: HandSetMarks.encode(
            HandSetMarks.decode(t['handSetFields'] as String?),
          ),
        );
      }).toList();
    }

    // Fall back to gas mix from samples
    final gasMix = diveData['gasMix'] as GasMix?;
    if (gasMix != null) {
      return [DiveTank(id: _uuid.v4(), gasMix: gasMix)];
    }

    return [];
  }

  /// Writes the dive's marine life, creating any species it names.
  ///
  /// `sightings.species_id` is a foreign key to `species`, so the species
  /// row has to exist first. [ImportedSpeciesResolver] matches on the
  /// scientific name and then the common name, which is what keeps an import
  /// from minting a twin of a species already in the bundled catalogue, even
  /// when the file names it in another language (issue #3033).
  ///
  /// Best effort per sighting: one unreadable entry must not fail a dive
  /// that is otherwise fine.
  Future<void> _importSightings(
    Map<String, dynamic> diveData,
    String diveId,
    ImportRepositories repos, {
    required int maxSeenAtSeconds,
  }) async {
    final repository = repos.speciesRepository;
    if (repository == null) return;
    final raw = diveData['sightings'];
    if (raw is! List || raw.isEmpty) return;
    final resolver = ImportedSpeciesResolver(repository);
    String? text(Object? value) => value is String ? value : null;

    for (final entry in raw) {
      if (entry is! Map) continue;
      // Typed with `is String` rather than a cast: a payload carrying a
      // number where a name belongs would otherwise throw out of this loop
      // and take the whole import with it, which is the opposite of the
      // best-effort contract above.
      final scientific = trimmedOrNull(text(entry['speciesScientificName']));
      final commonName = _sightingSpeciesName(entry);
      if (commonName == null) continue;

      try {
        final category = entry['speciesCategory'];
        final species = await resolver.resolve(
          commonName: commonName,
          scientificName: scientific,
          category: category is SpeciesCategory ? category : null,
          taxonomyClass: text(entry['speciesTaxonomyClass']),
          description: text(entry['speciesDescription']),
          isGroup: entry['speciesIsGroup'] is bool
              ? entry['speciesIsGroup'] as bool
              : null,
        );
        final amount = UddfSightingAmount.amountOf(entry);
        await repository.addSighting(
          diveId: diveId,
          speciesId: species.id,
          abundance: amount.abundance,
          count: amount.count,
          notes: entry['notes'] is String ? entry['notes'] as String : '',
          seenAtSeconds: switch (UddfSightingTime.of(entry)) {
            final s? when s <= maxSeenAtSeconds => s,
            _ => null,
          },
        );
      } catch (e) {
        _log.warning('Could not import a sighting for dive $diveId: $e');
      }
    }
  }

  List<MarineSighting> _buildSightings(Map<String, dynamic> diveData) {
    final sightingsData = diveData['sightings'] as List<Map<String, dynamic>>?;
    if (sightingsData == null) return [];

    return [
      for (final sightingData in sightingsData)
        if (sightingData['speciesRef'] case final String speciesRef
            when speciesRef.isNotEmpty)
          if (_sightingSpeciesName(sightingData) case final String name)
            if (UddfSightingAmount.amountOf(sightingData) case final amount)
              MarineSighting(
                id: _uuid.v4(),
                speciesId: speciesRef,
                speciesName: name,
                abundance: amount.abundance,
                count: amount.count,
                notes: sightingData['notes'] as String? ?? '',
                seenAtSeconds: UddfSightingTime.of(sightingData),
              ),
    ];
  }

  /// The name a sighting's species goes by, or null when it has none.
  ///
  /// A source may name the species outright, or only reference it. The
  /// scientific name beats the ref as a fallback: a Submersion ref is
  /// `species_<uuid>`, which makes a poor name. [_importSightings] and
  /// [_buildSightings] share this so the dive and the species row agree.
  String? _sightingSpeciesName(Map<dynamic, dynamic> entry) {
    String? text(Object? value) =>
        value is String ? trimmedOrNull(value) : null;
    final ref = text(entry['speciesRef']);
    return text(entry['speciesName']) ??
        text(entry['speciesScientificName']) ??
        (ref == null ? null : trimmedOrNull(_speciesNameFromRef(ref)));
  }

  String _speciesNameFromRef(String ref) {
    if (!ref.startsWith('species_')) return ref;
    return ref
        .substring(8)
        .split('_')
        .map(
          (word) => word.isNotEmpty
              ? word[0].toUpperCase() + word.substring(1)
              : word,
        )
        .join(' ');
  }

  /// The dive's notes, with the file's suit text when no wetsuit or drysuit
  /// ended up on the dive, such as when its gear was left out of the import
  /// (issue #6332).
  static String _notesWithUnlinkedSuit(
    Map<String, dynamic> diveData,
    List<EquipmentItem> linkedEquipment,
  ) {
    final notes = diveData['notes'] as String? ?? '';
    final suit = diveData['suitNoteIfUnlinked'];
    if (suit is! String) return notes;
    final linked = linkedEquipment.any(
      (item) =>
          (item.type == EquipmentType.wetsuit ||
              item.type == EquipmentType.drysuit) &&
          !namesOnlySuitAccessory(item.name),
    );
    return linked ? notes : DivingLogNoteLines.withSuitLine(notes, suit);
  }

  Future<List<EquipmentItem>> _resolveEquipmentRefs(
    dynamic equipmentRefsRaw,
    Map<String, String> equipmentIdMapping,
    EquipmentRepository repository,
  ) async {
    if (equipmentRefsRaw == null) return [];
    final equipmentRefs = equipmentRefsRaw is List
        ? equipmentRefsRaw.whereType<String>().toList()
        : <String>[];
    final result = <EquipmentItem>[];
    for (final oldRef in equipmentRefs) {
      final newId = equipmentIdMapping[oldRef];
      if (newId != null) {
        final equipment = await repository.getEquipmentById(newId);
        if (equipment != null) result.add(equipment);
      }
    }
    return result;
  }

  /// A fresh id for each event in [eventMaps] whose id the log already holds.
  Future<Map<String, String>> _freshIdsForTakenEvents(
    List<Map<String, dynamic>>? eventMaps,
    DiveRepository diveRepository,
  ) async {
    final ids = <String>[
      for (final map in eventMaps ?? const <Map<String, dynamic>>[])
        if (map['id'] case final String id when id.isNotEmpty) id,
    ];
    if (ids.isEmpty) return const {};
    final taken = await diveRepository.existingProfileEventIds(ids);
    return {for (final id in taken) id: _uuid.v4()};
  }

  Future<void> _storeTankPressures(
    List<Map<String, dynamic>> profileData,
    List<DiveTank> tanks,
    String diveId,
    TankPressureRepository repository,
  ) async {
    final pressuresByTank = tankPressuresFromImport(profileData, [
      for (final tank in tanks) tank.id,
    ]);
    if (pressuresByTank.isNotEmpty) {
      await repository.insertTankPressures(diveId, pressuresByTank);
    }
  }

  /// Returns the IDs of inline buddies created (not from the buddy section).
  Future<Set<String>> _linkBuddiesToDive(
    Map<String, dynamic> diveData,
    String diveId,
    String diverId,
    Map<String, String> buddyIdMapping,
    BuddyRepository repository, {
    required Future<String?> Function(String roleId) localRoleId,
  }) async {
    // Roles per person, collected from every source before any link is
    // written (issue #1221): the standard elements infer roles that add up
    // (DiveRoleSet.accumulate), while Submersion's exact <buddyroles> set,
    // when present, is the person's whole set.
    final inferred = <String, List<String>>{};
    final exact = <String, List<String>>{};
    void infer(String buddyId, String roleId) =>
        inferred.putIfAbsent(buddyId, () => []).add(roleId);

    // Link referenced buddies (from pre-imported buddy entities)
    final buddyRefsValue = diveData['buddyRefs'];
    final buddyRefs = buddyRefsValue is List
        ? buddyRefsValue.whereType<String>().toList()
        : <String>[];
    for (final buddyRef in buddyRefs) {
      final newBuddyId = buddyIdMapping[buddyRef];
      if (newBuddyId != null) {
        infer(newBuddyId, DiveRole.buddyId);
      }
    }

    // Link referenced dive guides (same buddy entities, different role)
    final guideRefsValue = diveData['diveGuideRefs'];
    final guideRefs = guideRefsValue is List
        ? guideRefsValue.whereType<String>().toList()
        : <String>[];
    for (final guideRef in guideRefs) {
      final newGuideId = buddyIdMapping[guideRef];
      if (newGuideId != null) {
        infer(newGuideId, DiveRole.diveGuideId);
      }
    }

    // Handle inline buddy names not in the diver section
    final inlineIds = <String>{};
    final unmatchedNamesValue = diveData['unmatchedBuddyNames'];
    final unmatchedNames = unmatchedNamesValue is List
        ? unmatchedNamesValue.whereType<String>().toList()
        : <String>[];
    for (final buddyName in unmatchedNames) {
      final (:buddy, :created) = await repository.resolveByName(
        buddyName,
        diverId: diverId,
      );
      if (buddy.diverId == null) {
        await repository.updateBuddy(buddy.copyWith(diverId: diverId));
      }
      infer(buddy.id, DiveRole.buddyId);
      if (created) inlineIds.add(buddy.id);
    }

    // Handle inline dive guide / divemaster names
    final unmatchedGuideValue = diveData['unmatchedDiveGuideNames'];
    final unmatchedGuides = unmatchedGuideValue is List
        ? unmatchedGuideValue.whereType<String>().toList()
        : <String>[];
    for (final guideName in unmatchedGuides) {
      final (buddy: guide, :created) = await repository.resolveByName(
        guideName,
        diverId: diverId,
      );
      if (guide.diverId == null) {
        await repository.updateBuddy(guide.copyWith(diverId: diverId));
      }
      infer(guide.id, DiveRole.diveGuideId);
      if (created) inlineIds.add(guide.id);
    }

    // Exact roles from Submersion's private <buddyroles> block (issue
    // #1737), one entry per role since #1221. They replace whatever the
    // standard elements inferred for that person. A role this diver lacks
    // can only be a custom role whose definition never arrived: it is
    // dropped, and stands in as a plain buddy only when nothing else of the
    // person's resolves (normalizeBuddy).
    final roleRefsValue = diveData['buddyRoleRefs'];
    final roleRefs = roleRefsValue is List ? roleRefsValue : const [];
    for (final entry in roleRefs) {
      if (entry is! Map) continue;
      final buddyRef = entry['buddyRef'];
      final roleId = entry['roleId'];
      if (buddyRef is! String || roleId is! String || roleId.isEmpty) continue;
      final newBuddyId = buddyIdMapping[buddyRef];
      if (newBuddyId == null) continue;
      final localId = await localRoleId(roleId);
      final roles = exact.putIfAbsent(newBuddyId, () => []);
      if (localId != null) roles.add(localId);
    }

    for (final buddyId in {...inferred.keys, ...exact.keys}) {
      await repository.addBuddyToDiveWithRoles(
        diveId,
        buddyId,
        exact.containsKey(buddyId)
            ? DiveRoleSet.normalizeBuddy(exact[buddyId]!)
            : DiveRoleSet.accumulate(inferred[buddyId]!),
      );
    }

    return inlineIds;
  }

  /// The id under which [diverId] holds the role the file calls [roleId],
  /// or null when this diver has no such role.
  ///
  /// Built-in ids stand as written. A custom role restored by this import
  /// resolves through [roleIdMapping] to this diver's copy (#1806). Any
  /// other id counts only if it already names one of this diver's custom
  /// roles: a dives-only file declares no roles, yet may name one the
  /// diver has. Custom roles are diver-scoped, so another diver's role
  /// does not count, as this diver's role list could only show its raw id.
  /// Ownership is memoized in [ownsRole] across one import, which has a
  /// single diver.
  Future<String?> _localRoleId(
    String roleId,
    String diverId,
    DiveRoleRepository? repository,
    Map<String, String> roleIdMapping,
    Map<String, bool> ownsRole,
  ) async {
    if (DiveRole.builtInIds.contains(roleId)) return roleId;
    final mapped = roleIdMapping[roleId];
    if (mapped != null) return mapped;
    if (repository == null) return null;
    final owned = ownsRole[roleId] ??=
        (await repository.getDiveRoleById(roleId))?.diverId == diverId;
    return owned ? roleId : null;
  }

  Future<void> _linkTagsToDive(
    Map<String, dynamic> diveData,
    String diveId,
    Map<String, String> tagIdMapping,
    TagRepository repository,
  ) async {
    final tagRefsValue = diveData['tagRefs'];
    final tagRefs = tagRefsValue is List
        ? tagRefsValue.whereType<String>().toList()
        : <String>[];
    for (final tagRef in tagRefs) {
      final newTagId = tagIdMapping[tagRef];
      if (newTagId != null) {
        await repository.addTagToDive(diveId, newTagId);
      }
    }
  }

  /// The curated `thickness_mm` row for an imported item that states a
  /// thickness designation ("5/4", "7mm"; issue #1824), stored the way the
  /// edit form stores it: the designation as text, its primary panel as the
  /// number. Null unless the item's type has a thickness in the catalog and
  /// the designation is one the edit form would accept.
  EquipmentAttribute? _importedThickness(
    String equipmentId,
    EquipmentType type,
    dynamic raw,
  ) {
    final designation = raw is String ? raw.trim() : '';
    if (designation.isEmpty || !isValidThicknessDesignation(designation)) {
      return null;
    }
    final hasThickness = EquipmentAttributeCatalog.attributesFor(
      type,
    ).any((def) => def.key == EquipmentAttrKeys.thicknessMm);
    if (!hasThickness) return null;
    return EquipmentAttribute.curated(
      equipmentId: equipmentId,
      key: EquipmentAttrKeys.thicknessMm,
      valueText: designation,
      valueNum: parsePrimaryThickness(designation),
    );
  }

  // -- Enum parsing helpers --

  EquipmentType _parseEquipmentType(dynamic value) {
    if (value is EquipmentType) return value;
    if (value is String) {
      return _parseEnumValue(value, EquipmentType.values) ??
          EquipmentType.other;
    }
    return EquipmentType.other;
  }

  EquipmentStatus _parseEquipmentStatus(dynamic value) {
    if (value is EquipmentStatus) return value;
    if (value is String) {
      return _parseEnumValue(value, EquipmentStatus.values) ??
          EquipmentStatus.active;
    }
    return EquipmentStatus.active;
  }

  /// Parsed agency or level text: parsers emit either an enum value or the
  /// file's own text (issue #690).
  static String? _certificationText(Object? value) => switch (value) {
    final CertificationAgency a => a.name,
    final CertificationLevel l => l.name,
    final String s => s,
    _ => null,
  };

  T? _parseEnumValue<T extends Enum>(String value, List<T> values) {
    final lowerValue = value.toLowerCase();
    for (final enumValue in values) {
      if (enumValue.name.toLowerCase() == lowerValue) return enumValue;
    }
    return null;
  }

  List<String> _parseStringList(dynamic value) {
    if (value is List) {
      return value.cast<String>().where((s) => s.isNotEmpty).toList();
    }
    if (value is String && value.isNotEmpty) {
      return value
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return [];
  }
}

class _DiveImportResult {
  final int count;
  final int inlineBuddies;
  final List<String> diveIds;
  final Map<int, String> diveIdByIndex;

  /// How many `dive_data_sources` rows were restored from `<source>` entries.
  final int restoredDataSources;

  /// The dive's UDDF id (`dive_<id>` in the file) to its new row id, for
  /// references parsed elsewhere in the file (condition phase 3a).
  final Map<String, String> diveIdBySourceUuid;

  const _DiveImportResult(
    this.count,
    this.inlineBuddies, [
    this.diveIds = const [],
    this.diveIdByIndex = const {},
    this.restoredDataSources = 0,
    this.diveIdBySourceUuid = const {},
  ]);
}

/// The refs in [list] (a parsed list of strings), else [single] alone: a file
/// written before #2515 carries one ref where newer files carry a list.
List<String> _refList(Object? list, Object? single) => [
  if (list is List)
    ...list.whereType<String>()
  else if (single is String)
    single,
];
