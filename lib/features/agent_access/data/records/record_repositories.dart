import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_price_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_group_repository.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/certification_agencies/data/repositories/custom_certification_repository.dart';
import 'package:submersion/features/certifications/data/repositories/certification_currency_repository.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/checklists/data/repositories/checklist_template_repository.dart';
import 'package:submersion/features/checklists/data/repositories/trip_checklist_repository.dart';
import 'package:submersion/features/checklists/data/repositories/trip_checklists_repository.dart';
import 'package:submersion/features/connections/data/repositories/connection_map_repository.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_fill_repository.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_pairing_repository.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_gear_note_repository.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_lab/data/repositories/dive_scenario_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_custom_field_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_feature_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_types/data/repositories/dive_type_repository.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/data/repositories/item_shares_repository.dart';
import 'package:submersion/features/divers/data/repositories/profile_hides_repository.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_move_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_observation_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_share_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_tag_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_kind_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_record_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/gps_log/data/repositories/gps_track_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_smart_album_repository.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_template_repository.dart';
import 'package:submersion/features/query/data/repositories/saved_query_repository.dart';
import 'package:submersion/features/rules/data/repositories/rule_repository.dart';
import 'package:submersion/features/safety/data/repositories/emergency_chamber_repository.dart';
import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_repository.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/tank_presets/data/repositories/tank_preset_repository.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/trips/data/repositories/itinerary_day_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_site_wish_repository.dart';
import 'package:submersion/features/trips/data/repositories/liveaboard_details_repository.dart';
import 'package:submersion/features/trips/data/repositories/side_trip_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_cylinder_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_equipment_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/universal_import/data/repositories/csv_preset_repository.dart';
import 'package:submersion/features/weight_presets/data/repositories/weight_preset_repository.dart';

/// The repositories the record catalogue reads through.
///
/// Built per MCP request, so everything is lazy: a call that reads one entity
/// constructs one repository. Repositories resolve the database through a
/// getter on each use, so a restore or storage move between calls swaps the
/// handle underneath them, and [db] does the same.
class RecordRepositories {
  RecordRepositories({this.activeDiverId});

  AppDatabase get db => DatabaseService.instance.database;

  /// The profile active in the app, for a write that acts as no diver of its
  /// own, such as an update of a saved plan, which no diver owns: the
  /// planner computes a plan with the active diver's settings. Null outside
  /// the app.
  final Future<String?> Function()? activeDiverId;

  late final buddies = BuddyRepository();
  late final buddyGroups = BuddyGroupRepository();
  late final buddyTags = TagLinkRepository(TagScope.buddies);
  late final centerGearNotes = DiveCenterGearNoteRepository();
  late final centerPrices = DiveCenterPriceRepository();
  late final centerTags = TagLinkRepository(TagScope.centers);
  late final centers = DiveCenterRepository();
  late final certifications = CertificationRepository();
  late final checklistTemplates = ChecklistTemplateRepository();
  late final computers = DiveComputerRepository();
  late final connectionMaps = ConnectionMapRepository();
  late final courseRequirements = CourseRequirementRepository();
  late final courses = CourseRepository();
  late final csvPresets = CsvPresetRepository();
  late final currency = CertificationCurrencyRepository();
  late final customCertifications = CustomCertificationRepository();
  late final divers = DiverRepository();
  late final diverSettings = DiverSettingsRepository();
  late final dives = DiveRepository();
  late final cylinderConfigs = CylinderConfigRepository();
  late final cylinderFills = CylinderFillRepository();
  late final cylinderPairings = CylinderPairingRepository();
  late final cylinderPassports = CylinderPassportRepository();
  late final divePlans = DivePlanRepository();
  late final divePlanSeries = DivePlanSeriesRepository(plans: divePlans);
  late final diveRoles = DiveRoleRepository();
  late final diveScenarios = DiveScenarioRepository();
  late final diveTypes = DiveTypeRepository();
  late final documents = DocumentRepository();
  late final emergencyChambers = EmergencyChamberRepository();
  late final equipment = EquipmentRepository();
  late final equipmentComponents = EquipmentComponentRepository();
  late final equipmentLocationMoves = EquipmentLocationMoveRepository();
  late final equipmentLocations = EquipmentLocationRepository();
  late final equipmentObservations = EquipmentObservationRepository();
  late final equipmentSets = EquipmentSetRepository();
  late final equipmentShares = EquipmentShareRepository();
  late final equipmentTags = EquipmentTagRepository();
  late final gpsTracks = GpsTrackRepository();
  late final incidents = IncidentRepository();
  late final itemShares = ItemSharesRepository();
  late final profileHides = ProfileHidesRepository();
  late final itineraryDays = ItineraryDayRepository();
  late final siteWishes = TripSiteWishRepository();
  late final tripCourses = TripCourseRepository();
  late final tripCosts = TripCostRepository();
  late final liveaboard = LiveaboardDetailsRepository();
  late final covers = CoverPhotoRepository();
  late final gearPhotos = GearPhotoRepository();
  late final media = MediaRepository();
  late final navTracks = NavTrackRepository();
  late final preDiveSessions = PreDiveSessionRepository();
  late final preDiveTemplates = PreDiveTemplateRepository();
  late final rules = RuleRepository();
  late final savedQueries = SavedQueryRepository();
  late final serviceKinds = ServiceKindRepository();
  late final serviceRecords = ServiceRecordRepository();
  late final safetyFindings = SafetyFindingsRepository();
  late final serviceSchedules = ServiceScheduleRepository();
  late final sideTrips = SideTripRepository();
  late final siteClassification = SiteClassificationRepository();
  late final siteFeatures = SiteFeatureRepository();
  late final siteTypes = SiteTypeRepository();
  late final sites = SiteRepository();
  late final smartAlbums = MediaSmartAlbumRepository();
  late final species = SpeciesRepository();
  late final speciesCovers = SpeciesCoverRepository();
  late final tags = TagRepository();
  late final tankPresets = TankPresetRepository();
  late final transmitters = TransmitterRepository();
  late final tripChecklistLists = TripChecklistsRepository();
  late final tripChecklists = TripChecklistRepository();
  late final tripCylinders = TripCylinderRepository();
  late final tripEquipment = TripEquipmentRepository();
  late final trips = TripRepository();
  late final weightEntries = DiverWeightEntryRepository();
  late final weightPresets = WeightPresetRepository();

  DiveCustomFieldRepository get customFields => DiveCustomFieldRepository(db);
}
