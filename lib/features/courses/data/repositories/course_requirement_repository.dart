import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/course_templates.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/courses/domain/entities/course_progress.dart';
import 'package:submersion/features/courses/domain/entities/course_requirement.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/dive_log/query/dive_query_entity.dart';
import 'package:submersion/features/query/app_query_registry.dart';
import 'package:submersion/features/query/data/query_id_set_runner.dart';

/// Maps a Drift row to the domain entity.
CourseRequirement mapCourseRequirementRow(CourseRequirementRow row) {
  return CourseRequirement(
    id: row.id,
    courseId: row.courseId,
    name: row.name,
    kind: RequirementKind.fromName(row.kind),
    targetCount: row.targetCount,
    completedAt: row.completedAt != null
        ? DateTime.fromMillisecondsSinceEpoch(row.completedAt!)
        : null,
    sortOrder: row.sortOrder,
    notes: row.notes,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    equipmentId: row.equipmentId,
    queryJson: row.queryJson,
  );
}

/// The dive query stored in [queryJson], or null when there is none or this
/// build cannot read or accept it. A requirement whose query is unusable
/// counts nothing rather than every dive.
QueryNode? courseRequirementQuery(String? queryJson) {
  if (queryJson == null || queryJson.isEmpty) return null;
  try {
    final decoded = jsonDecode(queryJson);
    if (decoded is! Map<String, dynamic>) return null;
    final node = queryNodeFromJson(decoded);
    if (!isValidCourseRequirementQuery(node)) {
      return null;
    }
    return node;
  } on Object {
    return null;
  }
}

bool isValidCourseRequirementQuery(QueryNode node) =>
    validateQuery(node, diveQueryEntity, appQueryRegistry).isEmpty;

/// Prepares local query caches and optionally follows the tables they and the
/// compiled queries read. An overlay carries another diver's service status.
typedef PrepareCourseQueries =
    Future<QueryCte?> Function(String diverId, Set<String> tables);

class CourseRequirementRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(CourseRequirementRepository);

  /// Deterministic junction id: the same (requirement, dive) pair yields the
  /// same id on every device, so concurrent links converge to one row under
  /// sync upsert and unlink tombstones match cross-device.
  static String linkIdFor(String requirementId, String diveId) =>
      const Uuid().v5(
        Namespace.url.value,
        'submersion:course-requirement-dive:$requirementId:$diveId',
      );

  /// Emits when either requirement table changes (sync writes included).
  Stream<void> watchRequirementsChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([
      _db.courseRequirements,
      _db.courseRequirementDives,
    ]),
  );

  /// Reads the definitions without running their queries or loading credits.
  Future<List<CourseRequirement>> getRequirements(String courseId) async {
    final rows =
        await (_db.select(_db.courseRequirements)
              ..where((t) => t.courseId.equals(courseId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.sortOrder),
                (t) => OrderingTerm.asc(t.createdAt),
              ]))
            .get();
    return rows.map(mapCourseRequirementRow).toList();
  }

  /// All requirements in sort order, with credited dives and derived progress.
  /// A dive excluded from statistics still counts toward course credit.
  // stats-scope-exempt: course credit is deliberate, not descriptive
  Future<CourseProgress> getCourseProgress(
    String courseId, {
    PrepareCourseQueries? prepareQueries,
  }) async {
    try {
      final requirements = await getRequirements(courseId);
      final diverId = requirements.any((r) => r.kind.isDerived)
          ? await _courseDiverId(courseId)
          : null;
      final queries = <String, CompiledQuery>{};
      final tables = <String>{};
      if (diverId != null) {
        for (final requirement in requirements) {
          final query = _compileRequirement(requirement, diverId);
          if (query != null) queries[requirement.id] = query;
          tables.addAll(_derivedTables(requirement, query));
        }
      }
      final cte = diverId != null && tables.isNotEmpty
          ? await prepareQueries?.call(diverId, tables)
          : null;

      final linksByRequirement = <String, List<RequirementDiveSummary>>{};
      if (requirements.isNotEmpty) {
        final linkQuery =
            _db.select(_db.courseRequirementDives).join([
                innerJoin(
                  _db.dives,
                  _db.dives.id.equalsExp(_db.courseRequirementDives.diveId),
                ),
                leftOuterJoin(
                  _db.diveSites,
                  _db.diveSites.id.equalsExp(_db.dives.siteId),
                ),
              ])
              ..where(
                _db.courseRequirementDives.requirementId.isIn(
                  requirements.map((r) => r.id).toList(),
                ),
              )
              ..orderBy([OrderingTerm.asc(_db.dives.diveDateTime)]);

        for (final row in await linkQuery.get()) {
          final link = row.readTable(_db.courseRequirementDives);
          final dive = row.readTable(_db.dives);
          final site = row.readTableOrNull(_db.diveSites);
          linksByRequirement
              .putIfAbsent(link.requirementId, () => [])
              .add(
                RequirementDiveSummary(
                  linkId: link.id,
                  diveId: dive.id,
                  diveNumber: dive.diveNumber,
                  // Dive times are wall-clock-as-UTC; decode with isUtc so
                  // the shown date never shifts with the device timezone.
                  dateTime: DateTime.fromMillisecondsSinceEpoch(
                    dive.diveDateTime,
                    isUtc: true,
                  ),
                  siteName: site?.name,
                ),
              );
        }
      }

      return CourseProgress(
        courseId: courseId,
        requirements: [
          for (final requirement in requirements)
            CourseRequirementProgress(
              requirement: requirement,
              linkedDives: linksByRequirement[requirement.id] ?? const [],
              derivedAmount: diverId == null
                  ? 0
                  : await _derivedAmount(
                      requirement,
                      diverId,
                      queries[requirement.id],
                      cte,
                    ),
            ),
        ],
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get course progress for course: $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<String?> _courseDiverId(String courseId) async {
    final course = await (_db.select(
      _db.courses,
    )..where((t) => t.id.equals(courseId))).getSingleOrNull();
    return course?.diverId;
  }

  /// Counts a requirement held in the editor against its course's logbook.
  Future<int> getDerivedAmount(
    CourseRequirement requirement, {
    PrepareCourseQueries? prepareQueries,
  }) async {
    if (!requirement.kind.isDerived) return 0;
    final diverId = await _courseDiverId(requirement.courseId);
    if (diverId == null) return 0;
    final query = _compileRequirement(requirement, diverId);
    final tables = _derivedTables(requirement, query);
    final cte = tables.isEmpty
        ? null
        : await prepareQueries?.call(diverId, tables);
    return _derivedAmount(requirement, diverId, query, cte);
  }

  CompiledQuery? _compileRequirement(
    CourseRequirement requirement,
    String diverId,
  ) {
    if (requirement.kind != RequirementKind.diveQuery) return null;
    final node = courseRequirementQuery(requirement.queryJson);
    if (node == null) return null;
    return compileQuery(
      node,
      diveQueryEntity,
      appQueryRegistry,
      diverId: diverId,
    );
  }

  Set<String> _derivedTables(
    CourseRequirement requirement,
    CompiledQuery? query,
  ) => switch (requirement.kind) {
    RequirementKind.ccrHours => {
      'dives',
      ...measuredRuntimeTables,
      if (requirement.equipmentId != null) 'dive_equipment',
    },
    _ => query?.tablesTouched ?? const {},
  };

  Future<int> _derivedAmount(
    CourseRequirement requirement,
    String diverId,
    CompiledQuery? query,
    QueryCte? cte,
  ) async => switch (requirement.kind) {
    RequirementKind.ccrHours => _ccrMinutes(diverId, requirement),
    RequirementKind.diveQuery when query != null => QueryIdSetRunner(_db).count(
      query,
      cte: cte,
      scope: (sql: _loggedDiveScope(query.rootAlias), params: [diverId]),
    ),
    _ => 0,
  };

  // stats-scope-exempt: course progress is operational, not descriptive
  static String _loggedDiveScope(String alias) =>
      '$alias.is_planned = 0 AND $alias.is_draft = 0 AND $alias.diver_id = ?';

  // stats-scope-exempt: course credit is operational, not descriptive
  Future<int> _ccrMinutes(String diverId, CourseRequirement requirement) async {
    final equipmentId = requirement.equipmentId;
    final row = await _db
        .customSelect(
          // Measured runtime only: bottom time is derived from a depth
          // threshold and never counts as runtime (#3304), so a dive with
          // nothing measured adds nothing (SUM skips its NULL).
          'SELECT COALESCE(SUM(${measuredRuntimeSecondsSql('d')}), 0) '
          'AS seconds FROM dives d '
          "WHERE d.dive_mode = 'ccr' AND ${_loggedDiveScope('d')} "
          '${equipmentId == null ? '' : 'AND EXISTS (SELECT 1 FROM '
                    'dive_equipment de WHERE de.dive_id = d.id '
                    'AND de.equipment_id = ?)'}',
          variables: [
            Variable.withString(diverId),
            if (equipmentId != null) Variable.withString(equipmentId),
          ],
          readsFrom: QueryIdSetRunner(
            _db,
          ).tablesNamed(_derivedTables(requirement, null)),
        )
        .getSingle();
    return row.read<int>('seconds') ~/ 60;
  }

  Future<CourseRequirement> createRequirement({
    required String courseId,
    required String name,
    required RequirementKind kind,
    int targetCount = 1,
    String? notes,
    String? equipmentId,
    String? queryJson,
  }) async {
    try {
      final id = _uuid.v4();
      final now = DateTime.now().millisecondsSinceEpoch;
      final maxSortOrder = await _getMaxSortOrder(courseId);

      await _db
          .into(_db.courseRequirements)
          .insert(
            CourseRequirementsCompanion(
              id: Value(id),
              courseId: Value(courseId),
              name: Value(name.trim()),
              kind: Value(kind.name),
              targetCount: Value(targetCount),
              sortOrder: Value(maxSortOrder + 1),
              notes: Value(notes),
              equipmentId: Value(equipmentId),
              queryJson: Value(queryJson),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      await _syncRepository.markRecordPending(
        entityType: 'courseRequirements',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Created requirement $id ($name) for course: $courseId');

      final row = await (_db.select(
        _db.courseRequirements,
      )..where((t) => t.id.equals(id))).getSingle();
      return mapCourseRequirementRow(row);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create requirement',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> updateRequirement(CourseRequirement requirement) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.courseRequirements,
      )..where((t) => t.id.equals(requirement.id))).write(
        CourseRequirementsCompanion(
          name: Value(requirement.name.trim()),
          kind: Value(requirement.kind.name),
          targetCount: Value(requirement.targetCount),
          // completedAt is only meaningful for checklist requirements. When
          // the kind is (or becomes) another, force it NULL so a later switch
          // back to checklist does not resurface a stale completion; for
          // checklist leave the column untouched (setChecklistComplete owns
          // it) rather than overwriting with a possibly-unhydrated value.
          completedAt: requirement.kind == RequirementKind.checklist
              ? const Value.absent()
              : const Value(null),
          sortOrder: Value(requirement.sortOrder),
          notes: Value(requirement.notes),
          equipmentId: Value(requirement.equipmentId),
          queryJson: Value(requirement.queryJson),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'courseRequirements',
        recordId: requirement.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Updated requirement: ${requirement.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update requirement: ${requirement.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> setChecklistComplete(String id, bool complete) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.courseRequirements,
      )..where((t) => t.id.equals(id))).write(
        CourseRequirementsCompanion(
          completedAt: Value(complete ? now : null),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'courseRequirements',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set checklist state: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete a requirement. FK cascade removes its junction rows, but sync
  /// needs a tombstone PER ROW (issue #466 lesson) or another device
  /// resurrects the links.
  Future<void> deleteRequirement(String id) async {
    try {
      final links = await (_db.select(
        _db.courseRequirementDives,
      )..where((t) => t.requirementId.equals(id))).get();

      await (_db.delete(
        _db.courseRequirements,
      )..where((t) => t.id.equals(id))).go();

      await _syncRepository.logDeletion(
        entityType: 'courseRequirements',
        recordId: id,
      );
      for (final link in links) {
        await _syncRepository.logDeletion(
          entityType: 'courseRequirementDives',
          recordId: link.id,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted requirement $id with ${links.length} links');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete requirement: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Append the template's rows to the course. Never destructive: applying
  /// twice duplicates rows, which is the user's explicit choice to fix.
  ///
  /// All rows insert in a single transaction, then the ids are marked pending
  /// and a single change notification fires (TripChecklistRepository pattern),
  /// instead of one write + markRecordPending + notifyLocalChange per row.
  Future<void> applyTemplate(String courseId, CourseTemplate template) async {
    if (template.requirements.isEmpty) return;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final pendingIds = <String>[];

      await _db.transaction(() async {
        var sortOrder = await _getMaxSortOrder(courseId);
        for (final item in template.requirements) {
          final id = _uuid.v4();
          await _db
              .into(_db.courseRequirements)
              .insert(
                CourseRequirementsCompanion(
                  id: Value(id),
                  courseId: Value(courseId),
                  name: Value(item.name.trim()),
                  kind: Value(item.kind.name),
                  targetCount: Value(item.targetCount),
                  sortOrder: Value(++sortOrder),
                  createdAt: Value(now),
                  updatedAt: Value(now),
                ),
              );
          pendingIds.add(id);
        }
      });

      for (final id in pendingIds) {
        await _syncRepository.markRecordPending(
          entityType: 'courseRequirements',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      SyncEventBus.notifyLocalChange();
      _log.info(
        'Applied template "${template.name}" '
        '(${pendingIds.length} requirements) to course: $courseId',
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to apply template to course: $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Credit [diveId] toward [requirementId]. Idempotent: the deterministic
  /// id plus insertOrIgnore make a duplicate link a silent no-op. Bumps the
  /// parent requirement so the junction rides the parent's sync delta.
  Future<void> linkDive({
    required String requirementId,
    required String diveId,
  }) async {
    try {
      final inserted = await _linkDive(
        requirementId: requirementId,
        diveId: diveId,
      );
      if (!inserted) return;

      SyncEventBus.notifyLocalChange();
      _log.info('Linked dive $diveId to requirement $requirementId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to link dive $diveId to requirement $requirementId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> unlinkDive({
    required String requirementId,
    required String diveId,
  }) async {
    try {
      final unlinked = await _unlinkDive(
        requirementId: requirementId,
        diveId: diveId,
      );
      if (!unlinked) return;
      SyncEventBus.notifyLocalChange();
      _log.info('Unlinked dive $diveId from requirement $requirementId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to unlink dive $diveId from requirement $requirementId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Candidate dives for crediting, capped at 10 and excluding dives already
  /// credited to any requirement of this course. Dives assigned to the course
  /// (dive_courses) always qualify and lead.
  ///
  /// A course in progress adds dives dated on/after its start, newest first:
  /// the dive just logged is the likely one. A completed course considers
  /// every dive of its diver, nearest its dates first in either direction: a
  /// course logged long after the fact is often dated by its certification,
  /// so its dives can precede the start, and recency says nothing about them.
  ///
  /// Deliberately does NOT apply DiveStatsScope. The diver linked this dive
  /// to the course on purpose; excluding it from statistics is a statement
  /// about their logbook averages, not a retraction of course credit. Do not
  /// "fix" this.
  // stats-scope-exempt: course credit is deliberate, not descriptive
  Future<List<RequirementDiveSummary>> getSuggestedDives(
    String courseId,
  ) async {
    try {
      final course = await (_db.select(
        _db.courses,
      )..where((t) => t.id.equals(courseId))).getSingleOrNull();
      if (course == null) return const [];

      const assigned = '''EXISTS (
                    SELECT 1 FROM dive_courses dc
                    WHERE dc.dive_id = d.id AND dc.course_id = ?1
                  )''';
      final completionDate = course.completionDate;
      // An undated course is a plan, not a time window. Assigned dives are
      // still visible through the explicit-link path, but no other dive is a
      // sensible suggestion yet.
      if (course.startDate == null) {
        return await _selectCandidates(
          course,
          window: 'AND $assigned',
          orderAndLimit: 'ORDER BY d.dive_date_time DESC LIMIT 10',
          variables: const [],
        );
      }
      // Course dates are local timestamps (Mark as Completed stores now), and
      // dive times are wall-clock UTC, so compare whole wall-clock days.
      final courseStart = _wallClockDayStart(course.startDate!);
      final courseEnd = completionDate == null
          ? null
          : _wallClockDayStart(completionDate) + Duration.millisecondsPerDay;

      return await _selectCandidates(
        course,
        window: completionDate != null
            ? ''
            : 'AND ($assigned OR d.dive_date_time >= ?3)',
        // ?4 is null while the course runs, which ties every dive at 0 and
        // leaves the order to the newest-first tie-break.
        orderAndLimit:
            '''
            ORDER BY CASE
                WHEN $assigned THEN 0
                WHEN d.dive_date_time < ?3 THEN ?3 - d.dive_date_time
                WHEN d.dive_date_time >= ?4 THEN d.dive_date_time - ?4
                ELSE 0
              END,
              d.dive_date_time DESC
            LIMIT 10
            ''',
        variables: [Variable.withInt(courseStart), Variable<int>(courseEnd)],
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get suggested dives for course: $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Every dive the course's diver could still credit, whenever it happened:
  /// the suggestions only ever reach the dives nearest the course. Excludes
  /// dives already credited to any requirement of this course, because
  /// [linkDive] would ignore them. Newest first, uncapped: the row is four
  /// columns, and a cap would hide the old dive this list exists to reach.
  // stats-scope-exempt: course credit is deliberate, not descriptive
  Future<List<RequirementDiveSummary>> getCreditableDives(
    String courseId,
  ) async {
    try {
      final course = await (_db.select(
        _db.courses,
      )..where((t) => t.id.equals(courseId))).getSingleOrNull();
      if (course == null) return const [];

      return await _selectCandidates(
        course,
        orderAndLimit: 'ORDER BY d.dive_date_time DESC',
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get creditable dives for course: $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The dives of [course]'s diver not yet credited to any of its
  /// requirements. A planned dive has not happened, so it earns no credit,
  /// and it can be dated months ahead (issue #5166), where it would head the
  /// suggestions. Binds ?1 to the course and ?2 to the diver; [window] and
  /// [orderAndLimit] number their own [variables] from ?3.
  // stats-scope-exempt: course credit is deliberate, not descriptive
  Future<List<RequirementDiveSummary>> _selectCandidates(
    Course course, {
    String window = '',
    required String orderAndLimit,
    List<Variable<Object>> variables = const [],
  }) async {
    final rows = await _db
        .customSelect(
          '''
            SELECT d.id, d.dive_number, d.dive_date_time,
                   s.name AS site_name
            FROM dives d
            LEFT JOIN dive_sites s ON s.id = d.site_id
            WHERE d.diver_id = ?2
              AND d.is_planned = 0
              $window
              AND d.id NOT IN (
                SELECT l.dive_id
                FROM course_requirement_dives l
                JOIN course_requirements r ON r.id = l.requirement_id
                WHERE r.course_id = ?1
              )
            $orderAndLimit
            ''',
          variables: [
            Variable.withString(course.id),
            Variable.withString(course.diverId),
            ...variables,
          ],
          readsFrom: {
            _db.dives,
            _db.diveCourses,
            _db.diveSites,
            _db.courseRequirementDives,
            _db.courseRequirements,
          },
        )
        .get();

    return [
      for (final row in rows)
        RequirementDiveSummary(
          diveId: row.data['id'] as String,
          diveNumber: row.data['dive_number'] as int?,
          // Wall-clock-as-UTC, same as the linked-dive summaries above.
          dateTime: DateTime.fromMillisecondsSinceEpoch(
            row.data['dive_date_time'] as int,
            isUtc: true,
          ),
          siteName: row.data['site_name'] as String?,
        ),
    ];
  }

  /// The wall-clock-UTC start of the day a stored course date falls on.
  int _wallClockDayStart(int courseDateMillis) => wallClockUtcDayStart(
    DateTime.fromMillisecondsSinceEpoch(courseDateMillis),
  ).millisecondsSinceEpoch;

  /// Credits [diveId] toward [requirementId] without telling sync: whether
  /// it was credited. A dive already crediting a requirement of the course
  /// is not credited again.
  Future<bool> _linkDive({
    required String requirementId,
    required String diveId,
  }) {
    final id = linkIdFor(requirementId, diveId);
    // Once-per-course invariant: a dive credits at most one requirement
    // of a course (the suggestion query already assumes this, but the
    // same suggestion list renders under every unsatisfied requirement,
    // so two taps before providers refresh could double-count). This
    // also covers the duplicate-link case for the same requirement:
    // Drift's insert return value cannot distinguish an ignored
    // conflict, so the check is explicit (importDiveRole pattern), and
    // a no-op must not bump the parent hlc or emit sync churn. The
    // check+insert runs in a transaction: two concurrent taps each yield
    // at their SELECT, so without the transaction both could observe no
    // existing link and insert different deterministic ids. Drift
    // serializes transactions, so the second one's SELECT sees the first
    // commit and returns early. Enforced locally at write time;
    // concurrent links from two devices to different requirements still
    // merge via sync and are resolved by the user unlinking one.
    return _db.transaction(() async {
      final existingInCourse = await _db
          .customSelect(
            'SELECT l.id FROM course_requirement_dives l '
            'JOIN course_requirements r ON r.id = l.requirement_id '
            'WHERE l.dive_id = ?1 AND r.course_id = '
            '(SELECT course_id FROM course_requirements WHERE id = ?2) '
            'LIMIT 1',
            variables: [
              Variable.withString(diveId),
              Variable.withString(requirementId),
            ],
          )
          .get();
      if (existingInCourse.isNotEmpty) return false;

      final now = DateTime.now().millisecondsSinceEpoch;
      await _db
          .into(_db.courseRequirementDives)
          .insert(
            CourseRequirementDivesCompanion(
              id: Value(id),
              requirementId: Value(requirementId),
              diveId: Value(diveId),
              createdAt: Value(now),
            ),
            mode: InsertMode.insertOrIgnore,
          );
      await _touchRequirement(requirementId, now);
      return true;
    });
  }

  /// Uncredits [diveId] from [requirementId] without telling sync: whether
  /// it was credited.
  Future<bool> _unlinkDive({
    required String requirementId,
    required String diveId,
  }) async {
    final id = linkIdFor(requirementId, diveId);
    final deleted = await (_db.delete(
      _db.courseRequirementDives,
    )..where((t) => t.id.equals(id))).go();
    if (deleted == 0) return false;
    await _syncRepository.logDeletion(
      entityType: 'courseRequirementDives',
      recordId: id,
    );
    await _touchRequirement(
      requirementId,
      DateTime.now().millisecondsSinceEpoch,
    );
    return true;
  }

  /// Writes a course page's requirements as its editing sitting holds them
  /// ([current]) over those it loaded ([loaded]), inside the sitting's
  /// transaction (issue #4527, phase 3). Only the difference is written, in
  /// an order the one-requirement-per-course rule allows: credits removed,
  /// requirements removed (a tombstone per credit), requirements added
  /// (keeping the id, order and tick the sitting gave them), requirements
  /// changed, then credits added. A credit for a requirement gone meanwhile,
  /// or for a dive that meanwhile credits another requirement of the course,
  /// is skipped. Whether it wrote anything.
  Future<bool> writeRequirementChanges(
    String courseId, {
    required List<CourseRequirementProgress> loaded,
    required List<CourseRequirementProgress> current,
  }) async {
    final before = {for (final r in loaded) r.requirement.id: r};
    final after = {for (final r in current) r.requirement.id: r};
    var wrote = false;

    for (final MapEntry(key: id, value: was) in before.entries) {
      final kept = after[id];
      if (kept == null) continue;
      final keptDives = {for (final d in kept.linkedDives) d.diveId};
      for (final dive in was.linkedDives) {
        if (keptDives.contains(dive.diveId)) continue;
        if (await _unlinkDive(requirementId: id, diveId: dive.diveId)) {
          wrote = true;
        }
      }
    }
    for (final id in before.keys) {
      // One deleted meanwhile has its tombstone already.
      if (after.containsKey(id) || !await _requirementExists(id)) continue;
      await deleteRequirement(id);
      wrote = true;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final row in current) {
      final requirement = row.requirement;
      final was = before[requirement.id]?.requirement;
      if (was == null) {
        await _insertRequirement(courseId, requirement, now);
        wrote = true;
      } else if (was != requirement) {
        if (await _writeRequirement(was, requirement, now)) wrote = true;
      }
    }
    for (final row in current) {
      final id = row.requirement.id;
      final had = {
        for (final d in before[id]?.linkedDives ?? const []) d.diveId,
      };
      final added = [
        for (final d in row.linkedDives)
          if (!had.contains(d.diveId)) d.diveId,
      ];
      if (added.isEmpty || !await _requirementExists(id)) continue;
      for (final diveId in added) {
        // A dive deleted meanwhile cannot be credited.
        if (!await _diveExists(diveId)) continue;
        if (await _linkDive(requirementId: id, diveId: diveId)) wrote = true;
      }
    }
    return wrote;
  }

  Future<bool> _diveExists(String id) async =>
      await (_db.select(
        _db.dives,
      )..where((t) => t.id.equals(id))).getSingleOrNull() !=
      null;

  Future<bool> _requirementExists(String id) async =>
      await (_db.select(
        _db.courseRequirements,
      )..where((t) => t.id.equals(id))).getSingleOrNull() !=
      null;

  /// Inserts [requirement] as a sitting made it: its own id, order and tick.
  Future<void> _insertRequirement(
    String courseId,
    CourseRequirement requirement,
    int now,
  ) async {
    await _db
        .into(_db.courseRequirements)
        .insert(
          CourseRequirementsCompanion(
            id: Value(requirement.id),
            courseId: Value(courseId),
            name: Value(requirement.name.trim()),
            kind: Value(requirement.kind.name),
            targetCount: Value(requirement.targetCount),
            completedAt: Value(requirement.completedAt?.millisecondsSinceEpoch),
            sortOrder: Value(requirement.sortOrder),
            notes: Value(requirement.notes),
            equipmentId: Value(requirement.equipmentId),
            queryJson: Value(requirement.queryJson),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await _syncRepository.markRecordPending(
      entityType: 'courseRequirements',
      recordId: requirement.id,
      localUpdatedAt: now,
    );
  }

  /// Writes the values of [requirement] the sitting changed from [was], the
  /// one it loaded, so a value changed meanwhile on another device (a tick,
  /// say) is kept where the diver did not touch it. Only a checklist
  /// requirement has a tick. Whether a row was written: none for one deleted
  /// meanwhile.
  Future<bool> _writeRequirement(
    CourseRequirement was,
    CourseRequirement requirement,
    int now,
  ) async {
    Value<T> changed<T>(T before, T after) =>
        before == after ? const Value.absent() : Value(after);
    final kindChanged = was.kind != requirement.kind;
    final completedAt = requirement.kind == RequirementKind.checklist
        ? requirement.completedAt?.millisecondsSinceEpoch
        : null;
    final written =
        await (_db.update(
          _db.courseRequirements,
        )..where((t) => t.id.equals(requirement.id))).write(
          CourseRequirementsCompanion(
            name: changed(was.name.trim(), requirement.name.trim()),
            kind: changed(was.kind.name, requirement.kind.name),
            // The kind determines the units and which condition is relevant.
            // Write those values together when changing kinds.
            targetCount: kindChanged
                ? Value(requirement.targetCount)
                : changed(was.targetCount, requirement.targetCount),
            completedAt:
                kindChanged && requirement.kind != RequirementKind.checklist
                ? const Value(null)
                : changed(was.completedAt?.millisecondsSinceEpoch, completedAt),
            sortOrder: changed(was.sortOrder, requirement.sortOrder),
            notes: changed(was.notes, requirement.notes),
            equipmentId: kindChanged
                ? Value(requirement.equipmentId)
                : changed(was.equipmentId, requirement.equipmentId),
            queryJson: kindChanged
                ? Value(requirement.queryJson)
                : changed(was.queryJson, requirement.queryJson),
            updatedAt: Value(now),
          ),
        );
    if (written == 0) return false;
    await _syncRepository.markRecordPending(
      entityType: 'courseRequirements',
      recordId: requirement.id,
      localUpdatedAt: now,
    );
    return true;
  }

  /// Bump the parent requirement's updatedAt and mark it sync-pending so
  /// its hlc advances -- junction delta export is gated on the parent hlc.
  Future<void> _touchRequirement(String requirementId, int now) async {
    await (_db.update(_db.courseRequirements)
          ..where((t) => t.id.equals(requirementId)))
        .write(CourseRequirementsCompanion(updatedAt: Value(now)));
    await _syncRepository.markRecordPending(
      entityType: 'courseRequirements',
      recordId: requirementId,
      localUpdatedAt: now,
    );
  }

  Future<int> _getMaxSortOrder(String courseId) async {
    final result = await _db
        .customSelect(
          'SELECT MAX(sort_order) AS max_order FROM course_requirements '
          'WHERE course_id = ?1',
          variables: [Variable.withString(courseId)],
        )
        .getSingleOrNull();
    return (result?.data['max_order'] as int?) ?? 0;
  }
}
