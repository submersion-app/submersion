part of 'app_database_migrations.dart';

/// beforeOpen backstop for the v288 course links (issue #2515), split out of
/// before_open.dart to keep it under the migration file size limit. The seed
/// only adds rows that `dives.course_id` names, so it cannot resurrect a
/// removed link.
extension BeforeOpenCourseLinks on AppDatabase {
  Future<void> _assertCourseLinks() async {
    await _assertDiveCourseSchema();
    _repaired += DataRepairCounts(dives: await seedDiveCourseLinks(this));
    // v386 backstop: every requirement read selects the whole row.
    await _assertCourseRequirementConditionColumns();
    // v460 backstop: every course read selects the whole row.
    await _assertCourseCostColumns();
    // v640 backstop: courses may be planned before their dates are known.
    await _assertUndatedCoursesSchema();
    // v610 backstop: every course read joins its instructors. The seed is
    // the rung's alone.
    await _assertCourseInstructorSchema();
  }
}
