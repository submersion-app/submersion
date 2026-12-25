import 'package:equatable/equatable.dart';

/// The part a person played in teaching a course (issue #5728). The name is
/// the slug stored in `course_instructors.role`.
enum CourseInstructorRole {
  instructor,
  assistantInstructor,
  diveMaster;

  /// The role a stored [slug] names; an unknown slug (one a newer version
  /// wrote) or none reads as [instructor].
  static CourseInstructorRole fromSlug(String? slug) {
    for (final role in values) {
      if (role.name == slug) return role;
    }
    return instructor;
  }
}

/// One person who taught a course (issue #5728): the buddy picked and/or
/// the name written down, their instructor number, and their role. The
/// typed name is the snapshot that survives the buddy's deletion.
class CourseInstructor extends Equatable {
  final String id;
  final String courseId;
  final String? buddyId;
  final String? name;
  final String? number;
  final CourseInstructorRole role;

  /// Position on the course, from 0.
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  const CourseInstructor({
    required this.id,
    required this.courseId,
    this.buddyId,
    this.name,
    this.number,
    this.role = CourseInstructorRole.instructor,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Whether the entry names nobody: no buddy, and no name or number once
  /// trimmed. A blank entry is not stored.
  bool get isBlank =>
      buddyId == null &&
      (name?.trim() ?? '').isEmpty &&
      (number?.trim() ?? '').isEmpty;

  CourseInstructor copyWith({
    String? id,
    String? courseId,
    String? buddyId,
    String? name,
    String? number,
    CourseInstructorRole? role,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearBuddyId = false,
    bool clearName = false,
    bool clearNumber = false,
  }) => CourseInstructor(
    id: id ?? this.id,
    courseId: courseId ?? this.courseId,
    buddyId: clearBuddyId ? null : (buddyId ?? this.buddyId),
    name: clearName ? null : (name ?? this.name),
    number: clearNumber ? null : (number ?? this.number),
    role: role ?? this.role,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    courseId,
    buddyId,
    name,
    number,
    role,
    sortOrder,
    createdAt,
    updatedAt,
  ];
}

/// The entry the course's single-instructor columns copy: the first, in
/// list order, whose role is Instructor; null when none is.
CourseInstructor? courseInstructorRepresentative(
  List<CourseInstructor> entries,
) {
  for (final entry in entries) {
    if (entry.role == CourseInstructorRole.instructor) return entry;
  }
  return null;
}
