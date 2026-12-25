import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How a course instructor's role reads (issue #5728).
extension CourseInstructorRoleDisplay on CourseInstructorRole {
  String label(AppLocalizations l) => switch (this) {
    CourseInstructorRole.instructor => l.courses_instructorRole_instructor,
    CourseInstructorRole.assistantInstructor =>
      l.courses_instructorRole_assistantInstructor,
    CourseInstructorRole.diveMaster => l.courses_instructorRole_diveMaster,
  };
}
