import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/agent_access/data/documents/training_documents.dart';
import 'package:submersion/features/agent_access/data/documents/trip_documents.dart';
import 'package:submersion/features/agent_access/data/records/record_entity.dart';
import 'package:submersion/features/agent_access/data/records/record_reader.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/records/record_scope.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_agency.dart';
import 'package:submersion/features/certification_agencies/domain/entities/custom_certification_level.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/entities/currency_event.dart';
import 'package:submersion/features/certifications/domain/entities/currency_pref.dart';
import 'package:submersion/features/certifications/domain/entities/currency_rule.dart';
import 'package:submersion/features/courses/data/repositories/course_instructor_edits.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/courses/domain/entities/course_requirement.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/query/data/query_id_set_runner.dart';

/// The diver's own certifications plus those of the diver's buddies, whose
/// `diver_id` is null. `query` lists only the first; the second are reached
/// from a buddy, so their ids must read too.
QueryScope _certificationScope(String diverId, String alias) => (
  sql:
      '($alias.diver_id = ? OR $alias.buddy_id IN '
      '(SELECT ${alias}b.id FROM buddies ${alias}b '
      'WHERE ${alias}b.diver_id = ?))',
  params: [diverId, diverId],
);

final _viaCertification = viaParent(
  'certifications',
  'certification_id',
  _certificationScope,
);

/// Buddies, certifications, courses and species.
List<RecordEntry> trainingEntries(RecordRepositories r) => [
  RecordEntity<Buddy>(
    name: 'buddies',
    table: 'buddies',
    scope: rootScope(QuerySubject.buddies),
    orderBy: 'r0.name COLLATE NOCASE',
    load: (ids, load) => loadEachOrAll(
      ids,
      r.buddies.getBuddyById,
      () => r.buddies.getAllBuddies(diverId: load.diverId),
      (b) => b.id,
    ),
    document: buddyDocument,
    summaryKeys: const ['name', 'email', 'certification_title', 'is_favorite'],
    blocks: {
      'certifications': (buddy, _) async => [
        for (final c in await r.certifications.getCertificationMetadataByBuddy(
          buddy.id,
        ))
          certificationDocument(c),
      ],
      // The reading profile's groups only (issue #5814).
      'groups': (buddy, load) async => [
        for (final g in await r.buddyGroups.groupsForBuddy(
          buddy.id,
          diverId: load.diverId,
        ))
          {'id': g.id, 'name': g.name, 'dive_center_id': g.diveCenterId},
      ],
      'tags': (buddy, _) async => [
        for (final t in await r.buddyTags.getTagsFor(buddy.id)) t.name,
      ],
    },
  ),
  // Buddy groups (issue #5814): the profile's own, never another's.
  RecordEntity<BuddyGroup>(
    name: 'buddy_groups',
    table: 'buddy_groups',
    scope: owned(),
    orderBy: 'r0.name COLLATE NOCASE',
    load: (ids, load) => loadEachOrAll(
      ids,
      r.buddyGroups.getGroup,
      () => r.buddyGroups.getGroups(diverId: load.diverId),
      (g) => g.id,
    ),
    document: buddyGroupDocument,
    summaryKeys: const ['name', 'dive_center_id'],
    blocks: {
      'members': (group, _) async => [
        for (final m in await r.buddyGroups.memberNames(group.id))
          {'id': m.id, 'name': m.name, 'name_suffix': m.nameSuffix},
      ],
    },
  ),
  RecordEntity<Certification>(
    name: 'certifications',
    table: 'certifications',
    scope: _certificationScope,
    orderBy: 'r0.issue_date DESC',
    // Metadata leaves the card images unread; the document never uses them.
    // A buddy's certification is not in the diver's list, so it reads alone.
    load: (ids, load) async {
      final own = byId(
        await r.certifications.getCertificationMetadata(diverId: load.diverId),
        (c) => c.id,
      );
      return {
        ...own,
        ...await loadEach([
          for (final id in ids)
            if (!own.containsKey(id)) id,
        ], r.certifications.getCertificationById),
      };
    },
    document: certificationDocument,
    summaryKeys: const ['name', 'agency', 'level', 'issue_date', 'expiry_date'],
    blocks: {
      'currency_prefs': (certification, _) async => [
        for (final p in await r.currency.getPrefs(certification.id))
          currencyPrefDocument(p),
      ],
      'currency_events': (certification, _) async => [
        for (final e in await r.currency.getEvents(certification.id))
          currencyEventDocument(e),
      ],
    },
  ),
  RecordEntity<CurrencyRule>(
    name: 'currency_rules',
    table: 'certification_currency_rules',
    scope: ownedNullOrBuiltIn(),
    orderBy: 'r0.name COLLATE NOCASE',
    load: (ids, _) async => byId(await r.currency.getRules(), (x) => x.id),
    document: currencyRuleDocument,
    summaryKeys: const ['name', 'clock_kind', 'lapse_days', 'is_built_in'],
  ),
  RecordEntity<CurrencyPref>(
    name: 'currency_prefs',
    table: 'certification_currency_prefs',
    scope: _viaCertification,
    parentColumn: 'certification_id',
    load: (ids, _) async => byId(await r.currency.getAllPrefs(), (p) => p.id),
    document: currencyPrefDocument,
    summaryKeys: const ['certification_id', 'rule_id', 'muted'],
  ),
  RecordEntity<CurrencyEvent>(
    name: 'currency_events',
    table: 'certification_currency_events',
    scope: _viaCertification,
    parentColumn: 'certification_id',
    orderBy: 'r0.certification_id, r0.event_date DESC',
    load: (ids, _) async => byId(await r.currency.getAllEvents(), (e) => e.id),
    document: currencyEventDocument,
    summaryKeys: const ['certification_id', 'event_type', 'event_date'],
  ),
  RecordEntity<CustomCertificationAgency>(
    name: 'custom_agencies',
    table: 'custom_certification_agencies',
    scope: ownedOrShared(),
    orderBy: 'r0.name COLLATE NOCASE',
    load: (ids, _) async =>
        byId(await r.customCertifications.getAllAgencies(), (a) => a.id),
    document: customAgencyDocument,
    summaryKeys: const ['name', 'is_shared'],
  ),
  RecordEntity<CustomCertificationLevel>(
    name: 'custom_levels',
    table: 'custom_certification_levels',
    scope: ownedOrShared(),
    parentColumn: 'agency_id',
    orderBy: 'r0.agency_id, r0.sort_order',
    load: (ids, _) async =>
        byId(await r.customCertifications.getAllLevels(), (l) => l.id),
    document: customLevelDocument,
    summaryKeys: const ['agency_id', 'name', 'is_progression'],
  ),
  RecordEntity<Course>(
    name: 'courses',
    table: 'courses',
    scope: rootScope(QuerySubject.courses),
    orderBy: 'r0.start_date DESC',
    load: (ids, load) => loadEachOrAll(
      ids,
      r.courses.getCourseById,
      () => r.courses.getAllCourses(diverId: load.diverId),
      (c) => c.id,
    ),
    document: courseDocument,
    // The reading profile's lines only: another's money is never read.
    extraFields: (ids, load) async {
      final lines = await r.tripCosts.getCourseLines();
      return {
        for (final id in ids)
          id: {
            'trip_costs': [
              for (final line in lines)
                if (line.courseId == id && line.diverId == load.diverId)
                  courseTripCostDocument(line),
            ],
          },
      };
    },
    summaryKeys: const ['name', 'agency', 'start_date', 'completion_date'],
    blocks: {
      'requirements': (course, _) async => [
        for (final p in await _requirements(r, course.id))
          courseRequirementDocument(p),
      ],
      'dive_ids': (course, load) async {
        final rows = await r.db
            .customSelect(
              'SELECT dive_id FROM dive_courses WHERE course_id = ? '
              'ORDER BY dive_id',
              variables: [Variable<String>(course.id)],
            )
            .get();
        return RecordReader(r.db).visibleRows(
          'dives',
          rootScope(QuerySubject.dives),
          [for (final row in rows) row.read<String>('dive_id')],
          load.diverId,
        );
      },
    },
  ),
  // Everyone who taught a course (issue #5728), as the course reads them.
  childEntity<CourseInstructor>(
    r,
    name: 'course_instructors',
    table: 'course_instructors',
    scope: viaParent('courses', 'course_id', rootScope(QuerySubject.courses)),
    parentColumn: 'course_id',
    orderBy: 'r0.course_id, r0.sort_order',
    idOf: (x) => x.id,
    byParents: (courses) => eachParent(
      courses,
      (id) async =>
          (await r.courses.getCourseById(id))?.instructors ?? const [],
    ),
    unstoredParents: (ids) => r.courses.coursesOfUnstoredInstructors(ids),
    document: courseInstructorDocument,
    summaryKeys: const ['course_id', 'name', 'role'],
  ),
  childEntity<CourseRequirement>(
    r,
    name: 'course_requirements',
    table: 'course_requirements',
    scope: viaParent('courses', 'course_id', rootScope(QuerySubject.courses)),
    parentColumn: 'course_id',
    orderBy: 'r0.course_id, r0.sort_order',
    idOf: (x) => x.id,
    byParents: (courses) => eachParent(courses, (id) => _requirements(r, id)),
    document: courseRequirementDocument,
    summaryKeys: const ['course_id', 'name', 'kind', 'completed_at'],
    blocks: {
      // The dives credited to it that the diver can see.
      'dive_ids': (requirement, load) async => RecordReader(r.db).visibleRows(
        'dives',
        rootScope(QuerySubject.dives),
        [
          for (final row
              in await r.db
                  .customSelect(
                    'SELECT dive_id FROM course_requirement_dives '
                    'WHERE requirement_id = ? ORDER BY created_at, id',
                    variables: [Variable.withString(requirement.id)],
                  )
                  .get())
            row.read<String>('dive_id'),
        ],
        load.diverId,
      ),
    },
  ),
  RecordEntity<Species>(
    name: 'species',
    table: 'species',
    scope: rootScope(QuerySubject.species),
    orderBy: 'r0.common_name COLLATE NOCASE',
    load: (ids, _) => loadEachOrAll(
      ids,
      r.species.getSpeciesById,
      r.species.getAllSpecies,
      (s) => s.id,
    ),
    document: speciesDocument,
    summaryKeys: const ['common_name', 'scientific_name', 'category'],
  ),
  RecordEntity<SpeciesCoverRecord>(
    name: 'species_covers',
    table: 'species_covers',
    scope: owned(),
    load: (ids, _) => r.speciesCovers.recordsByIds(ids),
    document: speciesCoverDocument,
    summaryKeys: const ['species_id', 'species_name', 'media_id'],
  ),
];

Future<List<CourseRequirement>> _requirements(
  RecordRepositories r,
  String courseId,
) => r.courseRequirements.getRequirements(courseId);
