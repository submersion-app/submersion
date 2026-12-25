import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/credential_rules.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/courses/data/repositories/course_instructor_edits.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// The people who taught a course (issue #5728), one at a time, through the
/// repository the course page saves with. Linking a buddy copies their name
/// and number unless the write gives them, as the page's picker does. A new
/// entry goes last; the order is the app's to change.
class CourseInstructorWrites extends WritableEntry {
  CourseInstructorWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'course_instructors';

  @override
  String get table => 'course_instructors';

  @override
  ChildOf get parent => const ChildOf(entity: 'courses', field: 'course_id');

  /// Every change here can change who the course's first Instructor is, or
  /// what they are called, and the course's instructor_* keys edit that one.
  @override
  Set<ChangeKind> get writesParent => const {
    ChangeKind.create,
    ChangeKind.update,
    ChangeKind.delete,
  };

  @override
  Set<String> get parentFieldsWritten => const {
    'instructor_id',
    'instructor_name',
    'instructor_number',
  };

  @override
  String get note =>
      'role is instructor, assistantInstructor or diveMaster. buddy_id links '
      'a buddy and copies their name and instructor number unless given. '
      "The course's instructor_* keys copy its first Instructor.";

  @override
  late final Map<String, FieldCodec> fields = {
    'course_id': const FieldCodec.reference('courses'),
    'buddy_id': const FieldCodec.reference('buddies', nullable: true),
    'name': const FieldCodec.text(maxLength: 100, nullable: true, trim: true),
    'number': const FieldCodec.text(maxLength: 100, nullable: true, trim: true),
    'role': FieldCodec.enumName(CourseInstructorRole.values),
  };

  @override
  Set<String> get requiredOnCreate => const {};

  /// An entry names somebody: a buddy, a name or a number, judged as it
  /// would be after the change. The store drops a blank entry, so a write
  /// leaving one would report a record that is not there.
  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    if (check.kind == ChangeKind.delete) return null;
    final entry = {...?check.document, ...check.values};
    String text(String key) => (entry[key] as String?)?.trim() ?? '';
    if (entry['buddy_id'] != null ||
        text('name').isNotEmpty ||
        text('number').isNotEmpty) {
      return null;
    }
    return const PlanBlock(
      BlockReason.invalidValue,
      'an instructor needs a buddy_id, a name or a number.',
    );
  }

  /// A course written by an older version shows the instructor its old
  /// columns name, with the id the first save stores the entry under.
  @override
  Future<Map<String, String>> unstoredParents(Set<String> ids) =>
      _r.courses.coursesOfUnstoredInstructors(ids);

  /// The name and number a newly linked buddy replaces.
  @override
  Future<SideEffects> sideEffects(
    String id,
    String? ownerId,
    RecordUpdate update,
    Map<String, Object?> document,
  ) async => SideEffects(
    fields: {
      for (final MapEntry(:key, :value) in (await _copied(
        update.values,
      )).entries)
        if (document[key] != value) key: value,
    },
  );

  @override
  Future<Map<String, Object?>> createDefaults(
    String diverId,
    Map<String, Object?> values,
  ) async => {
    'role': CourseInstructorRole.instructor.name,
    ...await _copied(values),
  };

  @override
  Future<String> create(String diverId, Map<String, Object?> values) {
    final now = DateTime.now();
    final courseId = values['course_id']! as String;
    return _r.courses.addInstructor(
      courseId,
      _applied(
        CourseInstructor(
          id: '',
          courseId: courseId,
          createdAt: now,
          updatedAt: now,
        ),
        values,
      ),
    );
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    final values = {...await _copied(update.values), ...update.values};
    if (!await _r.courses.updateInstructor(id, (e) => _applied(e, values))) {
      _gone(id);
    }
  }

  @override
  Future<void> delete(String id, String? ownerId) async {
    if (!await _r.courses.removeInstructor(id)) _gone(id);
  }

  /// The name and number a buddy named in [values] carries, as `name` and
  /// `number`, for each the write leaves out.
  Future<Map<String, Object?>> _copied(Map<String, Object?> values) async {
    final copy = await instructorCopy(_r, values['buddy_id']);
    return {
      if (!values.containsKey('name') && copy.containsKey('instructor_name'))
        'name': copy['instructor_name'],
      if (!values.containsKey('number') &&
          copy.containsKey('instructor_number'))
        'number': copy['instructor_number'],
    };
  }

  static CourseInstructor _applied(
    CourseInstructor e,
    Map<String, Object?> values,
  ) {
    T? kept<T>(String key, T? held) =>
        values.containsKey(key) ? values[key] as T? : held;
    return CourseInstructor(
      id: e.id,
      courseId: e.courseId,
      buddyId: kept('buddy_id', e.buddyId),
      name: kept('name', e.name),
      number: kept('number', e.number),
      role: values.containsKey('role')
          ? CourseInstructorRole.fromSlug(values['role'] as String?)
          : e.role,
      sortOrder: e.sortOrder,
      createdAt: e.createdAt,
      updatedAt: e.updatedAt,
    );
  }

  Never _gone(String id) => throw AgentToolException(
    AgentToolErrorCode.writeRefused,
    'Course instructor $id no longer exists.',
    details: {'id': id},
  );
}
