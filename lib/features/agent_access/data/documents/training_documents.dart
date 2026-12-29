import 'package:submersion/features/agent_access/data/documents/document_dates.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_level.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/entities/currency_event.dart';
import 'package:submersion/features/certifications/domain/entities/currency_pref.dart';
import 'package:submersion/features/certifications/domain/entities/currency_rule.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/courses/domain/entities/course_requirement.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';

/// The agent-facing document for a buddy. Contact details stay in; the photo
/// bytes never do.
Map<String, Object?> buddyDocument(Buddy b) => {
  'id': b.id,
  'diver_id': b.diverId,
  'linked_diver_id': b.linkedDiverId,
  'name': b.name,
  'name_suffix': b.nameSuffix,
  'email': b.email,
  'phone': b.phone,
  'country': b.country,
  'country_code': b.countryCode,
  'social_handle': b.socialHandle,
  'certification_level': b.certificationLevel,
  'certification_agency': b.certificationAgency,
  'certification_title': b.certificationTitle,
  'photo_path': b.photoPath,
  'notes': b.notes,
  'is_favorite': b.isFavorite,
  'excluded_from_rankings': b.excludedFromRankings,
  'card_id': b.cardId,
  'card_dive_count': b.cardDiveCount,
  'card_diving_since_date': calendarDate(b.cardDivingSince),
  'card_last_dive_date': calendarDate(b.cardLastDive),
  'card_received_at': instant(b.cardReceivedAt),
};

/// The agent-facing document for a buddy group (issue #5814): a shop's
/// people when it links a dive centre, or any other circle of buddies.
Map<String, Object?> buddyGroupDocument(BuddyGroup g) => {
  'id': g.id,
  'diver_id': g.diverId,
  'name': g.name,
  'dive_center_id': g.diveCenterId,
  'notes': g.notes,
  'member_ids': g.memberIds,
};

/// A certification without its card images, which are bytes.
Map<String, Object?> certificationDocument(Certification c) => {
  'id': c.id,
  'diver_id': c.diverId,
  'buddy_id': c.buddyId,
  'name': c.name,
  'agency': c.agency,
  'level': c.level,
  'additional_credentials': [
    for (final credential in c.additionalCredentials) credential.toJson(),
  ],
  'card_number': c.cardNumber,
  'credential_card_numbers': {
    for (final extra in c.additionalCardNumbers) extra.agency: extra.number,
  },
  'issue_date': calendarDate(c.issueDate),
  'expiry_date': calendarDate(c.expiryDate),
  'instructor_name': c.instructorName,
  'instructor_number': c.instructorNumber,
  'instructor_id': c.instructorId,
  'course_id': c.courseId,
  'card_id': c.cardId,
  'notes': c.notes,
  'is_archived': c.isArchived,
  'show_in_passport': c.showInPassport,
};

Map<String, Object?> currencyRuleDocument(CurrencyRule r) => {
  'id': r.id,
  'diver_id': r.diverId,
  'name': r.name,
  'clock_kind': r.clockKind.name,
  'agencies': [for (final a in r.agencies) a.name],
  'levels': [for (final l in r.levels) l.name],
  'lapse_days': r.lapseDays,
  'lead_days': r.leadDays,
  'counted_dive_type_ids': r.countedDiveTypeIds,
  'counted_dive_modes': [for (final m in r.countedDiveModes) m.name],
  'advisory_key': r.advisoryKey,
  'advisory_text': r.advisoryText,
  'supersedes_rule_id': r.supersedesRuleId,
  'is_built_in': r.isBuiltIn,
  // A scope array this build cannot read decodes to the empty "any" above;
  // the app matches such a rule to no card (issue #4942).
  'unreadable_scope': r.unreadableScope,
};

// A mapping this build cannot read is shown as inheriting the rule, which
// is what the engine applies in its place, not as the "any dive" it
// decodes to (issue #4942).
Map<String, Object?> currencyPrefDocument(CurrencyPref p) => {
  'id': p.id,
  'certification_id': p.certificationId,
  'rule_id': p.ruleId,
  'lapse_days_override': p.lapseDaysOverride,
  'lead_days_override': p.leadDaysOverride,
  'counted_dive_type_ids': p.unreadableMapping ? null : p.countedDiveTypeIds,
  'counted_dive_modes': p.unreadableMapping || p.countedDiveModes == null
      ? null
      : [for (final m in p.countedDiveModes!) m.name],
  'muted': p.muted,
};

Map<String, Object?> currencyEventDocument(CurrencyEvent e) => {
  'id': e.id,
  'certification_id': e.certificationId,
  'rule_id': e.ruleId,
  'event_type': e.eventType.name,
  'event_date': calendarDate(e.eventDate),
  'provider': e.provider,
  'notes': e.notes,
};

Map<String, Object?> customAgencyDocument(CustomCertificationAgency a) => {
  'id': a.id,
  'diver_id': a.diverId,
  'name': a.name,
  'color_argb': a.colorArgb,
  'is_shared': a.isShared,
};

Map<String, Object?> customLevelDocument(CustomCertificationLevel l) => {
  'id': l.id,
  'diver_id': l.diverId,
  'agency_id': l.agencyId,
  'name': l.name,
  'is_progression': l.isProgression,
  'sort_order': l.sortOrder,
  'is_shared': l.isShared,
};

Map<String, Object?> courseDocument(Course c) => {
  'id': c.id,
  'diver_id': c.diverId,
  'name': c.name,
  'agency': c.agency,
  'start_date': calendarDate(c.startDate),
  'completion_date': calendarDate(c.completionDate),
  // The single-instructor copy of the first Instructor (issue #5728).
  'instructor_id': c.instructorId,
  'instructor_name': c.instructorName,
  'instructor_number': c.instructorNumber,
  // Everyone who taught it, in order (issue #5728).
  'instructors': [for (final e in c.instructors) courseInstructorDocument(e)],
  'certification_id': c.certificationId,
  'location': c.location,
  'cost': c.cost,
  'cost_currency': c.costCurrency,
  'notes': c.notes,
};

/// One person who taught a course (issue #5728).
Map<String, Object?> courseInstructorDocument(CourseInstructor e) => {
  'id': e.id,
  'course_id': e.courseId,
  'buddy_id': e.buddyId,
  'name': e.name,
  'number': e.number,
  'role': e.role.name,
  'sort_order': e.sortOrder,
};

Map<String, Object?> courseRequirementDocument(CourseRequirement r) => {
  'id': r.id,
  'course_id': r.courseId,
  'name': r.name,
  'kind': r.kind.name,
  'target_count': r.targetCount,
  'completed_at': instant(r.completedAt),
  'sort_order': r.sortOrder,
  'notes': r.notes,
  'equipment_id': r.equipmentId,
  'query_json': r.queryJson,
};

Map<String, Object?> speciesDocument(Species s) => {
  'id': s.id,
  'common_name': s.commonName,
  'scientific_name': s.scientificName,
  'category': s.category.name,
  'is_group': s.isGroup,
  'taxonomy_class': s.taxonomyClass,
  'description': s.description,
  'photo_path': s.photoPath,
  'is_built_in': s.isBuiltIn,
};

Map<String, Object?> speciesCoverDocument(SpeciesCoverRecord c) => {
  'id': c.id,
  'species_id': c.speciesId,
  'species_name': c.speciesName,
  'media_id': c.mediaId,
  'identification_id': c.identificationId,
};
