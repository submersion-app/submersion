import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';

const _uuid = Uuid();

/// The courses of a trip (issue #5913), one at a time, through the
/// repository the trip and course pages save them with. A course is on a
/// trip once: putting it there again answers the link it has, with the new
/// days joined to its own.
class TripCourseWrites extends WritableEntry {
  TripCourseWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'trip_courses';

  @override
  String get table => 'trip_courses';

  @override
  ChildOf get parent => const ChildOf(entity: 'trips', field: 'trip_id');

  @override
  String get note =>
      'A course taken on the trip, planned or done. days are the calendar '
      'days it runs, each YYYY-MM-DD; an empty list is no days chosen. A '
      'dive logged for the course on the trip puts it there without a '
      'record here. course_id is set when the record is made.';

  @override
  final Map<String, FieldCodec> fields = const {
    'trip_id': FieldCodec.reference('trips'),
    'course_id': FieldCodec.reference('courses'),
    'days': FieldCodec.textList(maxItems: 366, maxLength: 10),
  };

  @override
  Set<String> get requiredOnCreate => const {'course_id'};

  @override
  Set<String> get createOnly => const {'course_id'};

  @override
  String? titleOf(Map<String, Object?> document) =>
      document['course_id'] as String?;

  @override
  Future<PlanBlock?> refuse(WriteCheck check) async {
    final days = check.values['days'];
    if (days is! String) return null;
    for (final day in (jsonDecode(days) as List).cast<String>()) {
      if (parseCourseDay(day) == null) {
        return PlanBlock(
          BlockReason.invalidValue,
          'days: "$day" is not a day, written like 2027-03-15.',
        );
      }
    }
    return null;
  }

  @override
  Future<String> create(String diverId, Map<String, Object?> values) async {
    final tripId = values['trip_id']! as String;
    final courseId = values['course_id']! as String;
    final now = DateTime.now();
    final link = TripCourseLink(
      id: _uuid.v4(),
      tripId: tripId,
      courseId: courseId,
      days: decodeCourseDays(values['days'] as String?),
      createdAt: now,
      updatedAt: now,
    );
    await _r.tripCourses.applyChanges(const [], [link]);
    // Read back, since a course already on the trip keeps the link it has.
    final stored = (await _r.tripCourses.getByCourseId(
      courseId,
    )).where((l) => l.tripId == tripId).firstOrNull;
    return stored?.id ?? _gone(link.id);
  }

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    if (update.values['days'] case final String days) {
      final link = await _r.tripCourses.getById(id) ?? _gone(id);
      await _r.tripCourses.applyChanges(
        [link],
        [link.copyWith(days: decodeCourseDays(days))],
      );
    }
  }

  @override
  Future<void> delete(String id, String? ownerId) async {
    final link = await _r.tripCourses.getById(id) ?? _gone(id);
    await _r.tripCourses.applyChanges([link], const []);
  }

  Never _gone(String id) => throw AgentToolException(
    AgentToolErrorCode.writeRefused,
    'Trip course $id no longer exists.',
    details: {'id': id},
  );
}
