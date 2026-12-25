import 'package:clock/clock.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/models/sort_state_codec.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/utils/local_day_changes.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/constants/course_field.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/models/entity_card_view_config.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';

/// Repository provider
final courseRepositoryProvider = Provider<CourseRepository>((ref) {
  return CourseRepository();
});

/// All courses provider.
///
/// Self-invalidates whenever the `courses` table changes (e.g. after a sync)
/// so the list refreshes automatically, while remaining a [FutureProvider] so
/// imperative `ref.read(provider.future)` reads still resolve.
final allCoursesProvider = FutureProvider<List<Course>>((ref) async {
  final repository = ref.watch(courseRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  return repository.getAllCourses(diverId: validatedDiverId);
});

/// In-progress courses provider (courses without completion date)
final inProgressCoursesProvider = FutureProvider<List<Course>>((ref) async {
  final repository = ref.watch(courseRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  return repository.getInProgressCourses(diverId: validatedDiverId);
});

/// Completed courses provider
final completedCoursesProvider = FutureProvider<List<Course>>((ref) async {
  final repository = ref.watch(courseRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  return repository.getCompletedCourses(diverId: validatedDiverId);
});

/// Sort state for course list
///
/// Comes back as the diver left it (issue #3748): the active diver's saved
/// sort, or the starting order below when there is none (or this build
/// cannot read it). Change it through `ListArrangementWrites`.
final courseSortProvider = Provider<SortState<CourseSortField>>(
  (ref) =>
      decodeSortState(
        ref.watch(
          settingsProvider.select((s) => s.listArrangements.courseSort),
        ),
        CourseSortField.values,
      ) ??
      const SortState(
        field: CourseSortField.startDate,
        direction: SortDirection.descending,
      ),
);

/// Apply sorting to a list of courses
List<Course> applyCourseSorting(
  List<Course> courses,
  SortState<CourseSortField> sort, {
  CertificationCatalog? catalog,
}) {
  final cat = catalog ?? CertificationCatalog.builtInOnly;
  final sorted = List<Course>.from(courses);

  sorted.sort((a, b) {
    int comparison;
    // For text fields, invert direction (user expects descending = A->Z)
    final invertForText =
        sort.field == CourseSortField.name ||
        sort.field == CourseSortField.agency;

    switch (sort.field) {
      case CourseSortField.name:
        comparison = compareTextForSort(a.name, b.name);
      case CourseSortField.startDate:
        comparison = _compareNullableDates(a.startDate, b.startDate);
      case CourseSortField.agency:
        comparison = cat
            .agency(a.agency)
            .interchangeName
            .compareTo(cat.agency(b.agency).interchangeName);
      case CourseSortField.status:
        // In progress first, then completed (by completion date)
        if (a.isInProgress && !b.isInProgress) {
          comparison = -1;
        } else if (!a.isInProgress && b.isInProgress) {
          comparison = 1;
        } else if (a.completionDate != null && b.completionDate != null) {
          comparison = a.completionDate!.compareTo(b.completionDate!);
        } else {
          comparison = _compareNullableDates(a.startDate, b.startDate);
        }
    }

    final nullDateFirst =
        sort.field == CourseSortField.startDate &&
        (a.startDate == null || b.startDate == null);
    if (nullDateFirst) {
      return comparison;
    }
    if (invertForText) {
      return sort.direction == SortDirection.ascending
          ? -comparison
          : comparison;
    }
    return sort.direction == SortDirection.ascending ? comparison : -comparison;
  });

  return sorted;
}

int _compareNullableDates(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  return a.compareTo(b);
}

/// Single course by ID provider
final courseByIdProvider = FutureProvider.family<Course?, String>((
  ref,
  id,
) async {
  final repository = ref.watch(courseRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  return repository.getCourseById(id);
});

/// A dive's courses, the representative first (#2515).
final coursesForDiveProvider = FutureProvider.family<List<Course>, String>((
  ref,
  diveId,
) async {
  final repository = ref.watch(courseRepositoryProvider);
  ref.invalidateSelfWhen(
    ref.watch(diveRepositoryProvider).watchDiveDetailChanges(),
  );
  // A sync can change only who taught a course (issue #5728).
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  return repository.getCoursesForDive(diveId);
});

/// Course for a specific certification
final courseForCertificationProvider = FutureProvider.family<Course?, String>((
  ref,
  certificationId,
) async {
  final repository = ref.watch(courseRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  // The link lives on the certification row (#2515).
  ref.invalidateSelfWhen(repository.watchCourseLinkChanges());
  return repository.getCourseForCertification(certificationId);
});

/// The certifications a course earned, earliest issued first (#2515).
final certificationsForCourseProvider =
    FutureProvider.family<List<Certification>, String>((ref, courseId) async {
      final repository = ref.watch(certificationRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchCertificationsChanges());
      return repository.getCertificationsForCourse(courseId);
    });

/// Dives for a specific course.
///
/// Self-invalidates on any `dives` table write (a merge/consolidate, a direct
/// edit, a sync apply, ...). The only manual invalidation paths are
/// [CourseListNotifier.linkDiveToCourse]/[CourseListNotifier.unlinkDiveFromCourse]
/// and the dive edit form's course reassignment; a merge or consolidate deletes
/// the losing dive straight through `DiveRepository.bulkDeleteDives`, bypassing
/// all of them. Without this the course detail page keeps listing a dive that
/// was merged away -- while `courseProgressProvider`, which already watches this
/// tick, drops it from the requirements section on the same page.
final courseDivesProvider = FutureProvider.family<List<Dive>, String>((
  ref,
  courseId,
) async {
  final diveRepository = ref.watch(diveRepositoryProvider);

  ref.invalidateSelfWhen(diveRepository.watchDivesChanges());
  // A link-only change touches dive_courses alone (#2515).
  ref.invalidateSelfWhen(
    ref.watch(courseRepositoryProvider).watchCourseLinkChanges(),
  );

  return diveRepository.getDivesForCourse(courseId);
});

/// Dive count for a course.
///
/// See [courseDivesProvider] for why this self-invalidates on dives-table
/// writes; `getDiveCountForCourse` counts the same rows.
///
/// Deliberately does NOT take the courses tick: the count is over
/// `dive_courses` (#2515), so it changes only on link writes and a course
/// rename would rebuild it for nothing.
final courseDiveCountProvider = FutureProvider.family<int, String>((
  ref,
  courseId,
) async {
  final repository = ref.watch(courseRepositoryProvider);
  final diveRepository = ref.watch(diveRepositoryProvider);

  ref.invalidateSelfWhen(diveRepository.watchDivesChanges());
  ref.invalidateSelfWhen(repository.watchCourseLinkChanges());

  return repository.getDiveCountForCourse(courseId);
});

/// Courses by agency id (built-in enum name or custom id)
final coursesByAgencyProvider = FutureProvider.family<List<Course>, String>((
  ref,
  agency,
) async {
  final repository = ref.watch(courseRepositoryProvider);
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  return repository.getCoursesByAgency(agency, diverId: validatedDiverId);
});

/// Course search provider
final courseSearchProvider = FutureProvider.family<List<Course>, String>((
  ref,
  query,
) async {
  final validatedDiverId = await ref.watch(
    validatedCurrentDiverIdProvider.future,
  );
  if (query.isEmpty) {
    return ref.watch(allCoursesProvider).value ?? [];
  }
  final repository = ref.watch(courseRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchCoursesChanges());
  return repository.searchCourses(query, diverId: validatedDiverId);
});

/// Course list notifier for mutations
class CourseListNotifier extends StateNotifier<AsyncValue<List<Course>>> {
  final CourseRepository _repository;
  final Ref _ref;
  String? _validatedDiverId;

  CourseListNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    logFailure(_initializeAndLoad(), CourseListNotifier, 'initialize and load');

    // Listen for diver changes and reload
    _ref.listen<String?>(currentDiverIdProvider, (previous, next) {
      if (previous != next) {
        state = const AsyncValue.loading();
        _ref.invalidate(validatedCurrentDiverIdProvider);
        _ref.invalidate(allCoursesProvider);
        _ref.invalidate(inProgressCoursesProvider);
        _ref.invalidate(completedCoursesProvider);
        logFailure(
          _initializeAndLoad(),
          CourseListNotifier,
          'initialize and load',
        );
      }
    });

    // Refresh when the courses table changes (e.g. a sync writes rows
    // directly).
    final tableChangeSub = _repository.watchCoursesChanges().listen(
      (_) => _silentReloadCourses(),
    );
    _ref.onDispose(tableChangeSub.cancel);
  }

  Future<void> _initializeAndLoad() async {
    state = const AsyncValue.loading();
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadCourses();
  }

  Future<void> _loadCourses() async {
    state = const AsyncValue.loading();
    try {
      final courses = await _repository.getAllCourses(
        diverId: _validatedDiverId,
      );
      state = AsyncValue.data(courses);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Reload without flipping to a loading state, so table-driven refreshes
  /// (e.g. after a sync write) do not flash a spinner over existing data.
  /// Resolves the validated diver id first so a tick arriving before
  /// initialization completes still scopes the query correctly.
  Future<void> _silentReloadCourses() async {
    try {
      _validatedDiverId = await _ref.read(
        validatedCurrentDiverIdProvider.future,
      );
      final courses = await _repository.getAllCourses(
        diverId: _validatedDiverId,
      );
      if (mounted) state = AsyncValue.data(courses);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> refresh() async {
    // Get fresh validated diver ID before loading
    final validatedId = await _ref.read(validatedCurrentDiverIdProvider.future);
    _validatedDiverId = validatedId;
    await _loadCourses();
    _ref.invalidate(allCoursesProvider);
    _ref.invalidate(inProgressCoursesProvider);
    _ref.invalidate(completedCoursesProvider);
  }

  Future<void> updateCourse(Course course) async {
    await _repository.updateCourse(course);
    await refresh();
    _ref.invalidate(courseByIdProvider(course.id));
  }

  Future<void> deleteCourse(String id) async {
    await _repository.deleteCourse(id);
    await refresh();
  }

  Future<void> linkDiveToCourse(String diveId, String courseId) async {
    await _repository.linkDiveToCourse(diveId, courseId);
    _ref.invalidate(coursesForDiveProvider(diveId));
    _ref.invalidate(courseDivesProvider(courseId));
    _ref.invalidate(courseDiveCountProvider(courseId));
  }

  Future<void> unlinkDiveFromCourse(String diveId, String courseId) async {
    await _repository.unlinkDiveFromCourse(diveId, courseId);
    _ref.invalidate(coursesForDiveProvider(diveId));
    _ref.invalidate(courseDivesProvider(courseId));
    _ref.invalidate(courseDiveCountProvider(courseId));
  }

  /// Makes the course's earned certifications exactly [certificationIds]
  /// (#2515).
  Future<void> setCourseCertifications(
    String courseId,
    List<String> certificationIds,
  ) async {
    await _repository.setCourseCertifications(courseId, certificationIds);
    _ref.invalidate(courseByIdProvider(courseId));
    _ref.invalidate(certificationsForCourseProvider(courseId));
    await refresh();
  }
}

final courseListNotifierProvider =
    StateNotifierProvider<CourseListNotifier, AsyncValue<List<Course>>>((ref) {
      final repository = ref.watch(courseRepositoryProvider);
      return CourseListNotifier(repository, ref);
    });

/// Count of in-progress courses (for badges)
final inProgressCourseCountProvider = FutureProvider<int>((ref) async {
  final courses = await ref.watch(inProgressCoursesProvider.future);
  return courses.length;
});

// ============================================================================
// Course List View Mode
// ============================================================================

/// The course list's view mode, as the diver left it (issue #3748); same
/// contract as [diveListViewModeProvider].
final courseListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.courseListViewMode));
});

// ============================================================================
// Course Highlighted ID (table-mode row highlight + phone-mode last-visited)
// ============================================================================

/// Tracks the currently highlighted course. Used by the table's row highlight
/// and by the phone-mode list to tint the last-visited course card on return
/// from the detail page.
final highlightedCourseIdProvider = StateProvider<String?>((ref) => null);

// ============================================================================
// Course Table View Config
// ============================================================================

/// Provider for the course table view column configuration.
///
/// Persists column visibility, order, widths, and sort state per diver using
/// [ViewConfigRepository] under the key 'table_courses'.
final courseTableConfigProvider =
    StateNotifierProvider<
      EntityTableConfigNotifier<CourseField>,
      EntityTableViewConfig<CourseField>
    >((ref) {
      final notifier = EntityTableConfigNotifier<CourseField>(
        defaultConfig: EntityTableViewConfig<CourseField>(
          columns: [
            EntityTableColumnConfig(
              field: CourseField.courseName,
              isPinned: true,
            ),
            EntityTableColumnConfig(field: CourseField.agency),
            EntityTableColumnConfig(field: CourseField.startDate),
            EntityTableColumnConfig(field: CourseField.completionDate),
            EntityTableColumnConfig(field: CourseField.isCompleted),
            EntityTableColumnConfig(field: CourseField.location),
          ],
        ),
        fieldFromName: CourseFieldAdapter.instance.fieldFromName,
      );
      final diverId = ref.watch(currentDiverIdProvider);
      if (diverId != null) {
        final repo = ref.watch(viewConfigRepositoryProvider);
        notifier.init(repo, diverId, 'table_courses');
      }
      return notifier;
    });

// ============================================================================
// Course Card View Config
// ============================================================================

/// Default card slot configuration for the detailed course card view.
/// Courses only support the detailed card layout (no compact variant).
final courseDetailedCardConfigProvider =
    StateProvider<EntityCardViewConfig<CourseField>>(
      (ref) => const EntityCardViewConfig<CourseField>(
        slots: [
          EntityCardSlotConfig(slotId: 'title', field: CourseField.courseName),
          EntityCardSlotConfig(slotId: 'subtitle', field: CourseField.agency),
          EntityCardSlotConfig(slotId: 'stat1', field: CourseField.startDate),
          EntityCardSlotConfig(slotId: 'stat2', field: CourseField.isCompleted),
        ],
        extraFields: [],
      ),
    );

/// Today, for the course screens that tell an upcoming course from one under
/// way. Every card reads this one value, so they agree, and it moves on when
/// the local calendar day changes, so a screen left open across midnight
/// does not keep yesterday's status.
final courseTodayProvider = Provider.autoDispose<DateTime>((ref) {
  ref.invalidateSelfWhen(localDayChanges());
  return clock.now();
});
