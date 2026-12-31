import 'package:submersion/core/services/sync/conflict_reference.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_display.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/species_name_lookup.dart';
import 'package:submersion/features/site_types/presentation/site_type_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Separator between the parts of a composed conflict title.
const String kConflictSummarySeparator = ' • ';

/// What to call a resolved reference in the conflict dialog.
///
/// Most columns are named after the entity they point at, so the target type
/// carries the label. The handful of columns that point at the same entity for
/// a different reason (a related dive, a course instructor) name themselves.
String conflictReferenceLabel(
  AppLocalizations l10n,
  ConflictReference reference,
) {
  switch (reference.field) {
    case 'relatedDiveId':
      return l10n.settings_conflict_ref_relatedDive;
    case 'linkedDiveId':
      return l10n.settings_conflict_ref_linkedDive;
    case 'sourceDiveId':
      return l10n.settings_conflict_ref_sourceDive;
    case 'followedDiveId':
      return l10n.settings_conflict_ref_followedDive;
    case 'instructorId':
      return l10n.settings_conflict_ref_instructor;
    case 'signerId':
      return l10n.settings_conflict_ref_signer;
    case 'diverRole':
      return l10n.settings_conflict_ref_yourRole;
    case 'regulatorEquipmentId':
    case 'extraRegulatorIds':
      return l10n.settings_conflict_ref_regulator;
    case 'viaEquipmentId':
      return l10n.settings_conflict_ref_attachedThrough;
    case 'viaSetId':
      return l10n.settings_conflict_ref_appliedSet;
    case 'parentEquipmentId':
      return l10n.settings_conflict_ref_installedIn;
    case 'componentEquipmentId':
      return l10n.settings_conflict_ref_component;
    case 'transmitterEquipmentId':
      return l10n.settings_conflict_ref_transmitter;
    case 'bagEquipmentId':
      return l10n.settings_conflict_ref_packedIn;
    case 'fillCardId':
      return l10n.enum_equipmentType_fillCard;
    case 'sellerBuddyId':
    case 'sellerDiveCenterId':
      return l10n.settings_conflict_ref_soldBy;
    case 'buyerBuddyId':
    case 'buyerDiveCenterId':
      return l10n.settings_conflict_ref_soldTo;
    case 'linkedDiverId':
      return l10n.settings_conflict_ref_samePerson;
    // The one photo standing for a site, dive, trip or gear item (issues
    // #2023 and #3355), not one of its photos.
    case 'coverMediaId':
      return l10n.media_cover_semanticLabel;
  }
  switch (reference.targetType) {
    case 'dives':
      return l10n.settings_conflict_ref_dive;
    case 'diveSites':
      return l10n.settings_conflict_ref_diveSite;
    case 'tags':
      return l10n.settings_conflict_ref_tag;
    case 'diveTypes':
      return l10n.settings_conflict_ref_diveType;
    case 'diveRoles':
      return l10n.settings_conflict_ref_diveRole;
    case 'weightPresets':
      return l10n.settings_conflict_ref_weightPreset;
    case 'siteTypes':
      return l10n.settings_conflict_ref_siteType;
    case 'divers':
      return l10n.settings_conflict_ref_diver;
    case 'buddies':
      return l10n.settings_conflict_ref_buddy;
    case 'equipment':
      return l10n.settings_conflict_ref_equipment;
    case 'equipmentSets':
      return l10n.settings_conflict_ref_equipmentSet;
    case 'cylinderConfigs':
      return l10n.settings_conflict_ref_cylinderConfig;
    case 'diveComputers':
      return l10n.settings_conflict_ref_diveComputer;
    case 'diveDataSources':
      return l10n.settings_conflict_ref_dataSource;
    case 'importedFiles':
      return l10n.settings_conflict_ref_importedFile;
    case 'diveTanks':
      return l10n.settings_conflict_ref_tank;
    case 'diveWeights':
      return l10n.settings_conflict_ref_weight;
    case 'diveCustomFields':
      return l10n.settings_conflict_ref_customField;
    case 'gasSwitches':
      return l10n.settings_conflict_ref_gasSwitch;
    case 'diveProfileEvents':
      return l10n.settings_conflict_ref_profileEvent;
    case 'diveScenarios':
      return l10n.settings_conflict_ref_scenario;
    case 'divePlanTanks':
      return l10n.settings_conflict_ref_plannedTank;
    case 'divePlans':
      return l10n.settings_conflict_ref_divePlan;
    case 'divePlanSeries':
      return l10n.settings_conflict_ref_divePlanSeries;
    case 'trips':
      return l10n.settings_conflict_ref_trip;
    case 'tripCylinders':
      return l10n.settings_conflict_ref_tripCylinder;
    case 'diveCenters':
      return l10n.settings_conflict_ref_diveCenter;
    case 'courses':
      return l10n.settings_conflict_ref_course;
    case 'certifications':
      return l10n.settings_conflict_ref_certification;
    case 'documents':
      return l10n.settings_conflict_ref_document;
    case 'courseRequirements':
      return l10n.settings_conflict_ref_courseRequirement;
    case 'serviceKinds':
      return l10n.settings_conflict_ref_serviceKind;
    case 'equipmentLocations':
      return l10n.settings_conflict_ref_equipmentLocation;
    case 'equipmentObservations':
      return l10n.settings_conflict_ref_gearCheckIn;
    case 'species':
      return l10n.settings_conflict_ref_species;
    case 'sightings':
      return l10n.settings_conflict_ref_sighting;
    case 'media':
      return l10n.settings_conflict_ref_media;
    case 'mediaSubscriptions':
      return l10n.settings_conflict_ref_mediaSubscription;
    case 'connectedAccounts':
      return l10n.settings_conflict_ref_connectedAccount;
    case 'preDiveSessions':
      return l10n.settings_conflict_ref_preDiveSession;
    case 'checklistTemplates':
      return l10n.settings_conflict_ref_checklistTemplate;
    case 'preDiveChecklistTemplates':
      return l10n.settings_conflict_ref_preDiveChecklistTemplate;
    case 'tripChecklists':
      return l10n.settings_conflict_ref_tripChecklist;
    case 'tripChecklistSections':
      return l10n.settings_conflict_ref_tripChecklistSection;
    case 'checklistTemplateSections':
      return l10n.settings_conflict_ref_checklistTemplateSection;
    case 'preDiveChecklistTemplateSections':
      return l10n.settings_conflict_ref_preDiveChecklistTemplateSection;
    case 'preDiveSessionSections':
      return l10n.settings_conflict_ref_preDiveSessionSection;
    default:
      return humanizeEntityType(reference.targetType);
  }
}

/// The referenced record in one line: its name, its date, or both. A record
/// that is not in the local library says so rather than rendering blank; one
/// that is present but carries no anchor at all (an unnamed dive tank, say)
/// falls back to a short id, which at least tells the two versions apart.
String conflictReferenceValue(
  AppLocalizations l10n,
  UnitFormatter units,
  ConflictReference reference,
) {
  if (reference.isMissing) return l10n.settings_conflict_ref_missing;
  final date = reference.timestamp == null
      ? null
      : units.formatDate(reference.timestamp);
  final name = conflictReferenceName(l10n, reference);
  if (name != null && date != null) {
    return l10n.settings_conflict_ref_named(name, date);
  }
  return name ?? date ?? shortRecordId(reference.recordId);
}

/// The referenced record's name as the rest of the app shows it: a built-in
/// row's stored English name is swapped for its translation (#3026), and
/// anything else, a diver's own row or an id no helper knows, keeps the
/// stored name. A built-in species the diver renamed keeps its stored name
/// too (#3669).
String? conflictReferenceName(
  AppLocalizations l10n,
  ConflictReference reference,
) {
  final source = reference.builtInSource;
  if (source == null) return reference.name;
  final translated = switch (source.targetType) {
    'diveTypes' => builtInDiveTypeName(l10n, source.id),
    'diveRoles' => builtInDiveRoleName(l10n, source.id),
    'siteTypes' => builtInSiteTypeName(l10n, source.id),
    'species' => switch (reference.name) {
      final name? => localizedSpeciesName(l10n, source.id, name),
      null => builtInSpeciesName(l10n, source.id),
    },
    _ => null,
  };
  return translated ?? reference.name;
}

/// The leading segment of a record id, the way a user would quote one.
String shortRecordId(String recordId) =>
    '#${recordId.length <= 8 ? recordId : recordId.substring(0, 8)}';

/// Names the conflicting record from the records it points at, for junction
/// and relation entities that have no name of their own. Null when nothing
/// resolved, so the caller can fall back to the entity type and id.
String? conflictReferenceSummary(
  AppLocalizations l10n,
  List<ConflictReference> references,
) {
  final names = [
    for (final reference in references) ?conflictReferenceName(l10n, reference),
  ];
  if (names.isEmpty) return null;
  return names.take(3).join(kConflictSummarySeparator);
}

/// Turns a sync entity type into readable words: `diveTags` -> `Dive Tags`.
/// Used for the entity types that have no dedicated label of their own.
String humanizeEntityType(String entityType) {
  final spaced = entityType
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp(r'(?<=[a-z0-9])(?=[A-Z])'), (_) => ' ');
  return spaced
      .split(' ')
      .where((word) => word.isNotEmpty)
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}
