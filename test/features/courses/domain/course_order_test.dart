import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/courses/domain/course_order.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';

/// The order courses are listed in, with some not dated yet (issue #5677).
void main() {
  Course course(String id, {DateTime? start, DateTime? completion}) => Course(
    id: id,
    diverId: 'd',
    name: id,
    agency: 'padi',
    startDate: start,
    completionDate: completion,
    createdAt: DateTime(2024),
    updatedAt: DateTime(2024),
  );

  final planned = course('planned');
  final started = course('started', start: DateTime(2024, 5));
  final older = course(
    'older',
    start: DateTime(2020),
    completion: DateTime(2020, 2),
  );
  final noStart = course('noStart', completion: DateTime(2022));
  final all = [older, started, noStart, planned];

  List<String> ids(Iterable<Course> courses) => [for (final c in courses) c.id];

  test('newest first: a plan leads, and a completed course with no start '
      'goes by its completion', () {
    expect(ids([...all]..sort(compareCoursesByDate)), [
      'planned',
      'started',
      'noStart',
      'older',
    ]);
  });

  test('oldest first: a plan still leads', () {
    expect(
      ids(
        [...all]
          ..sort((a, b) => compareCoursesByDate(a, b, newestFirst: false)),
      ),
      ['planned', 'older', 'noStart', 'started'],
    );
  });

  test('open courses come before completed ones, plans among them', () {
    final recent = course('recent', completion: DateTime(2025));
    expect(ids([recent, ...all]..sort(compareCoursesOpenFirst)), [
      'planned',
      'started',
      'recent',
      'noStart',
      'older',
    ]);
  });

  test('undatedCoursesLast moves only the plans', () {
    final second = course('second', start: DateTime(2023));
    expect(ids(undatedCoursesLast([planned, started, second])), [
      'started',
      'second',
      'planned',
    ]);
  });
}
