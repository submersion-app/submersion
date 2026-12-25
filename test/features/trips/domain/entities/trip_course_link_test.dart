import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';

/// The identity of a course on a trip (issue #5913).
void main() {
  TripCourseLink link(String tripId, String courseId, {int day = 1}) =>
      TripCourseLink(
        tripId: tripId,
        courseId: courseId,
        days: [DateTime(2027, 3, day)],
        createdAt: DateTime(2026, 12, day),
        updatedAt: DateTime(2026, 12, day),
      );

  test('the same course on the same trip has one id on every device', () {
    // Written out: synced libraries hold this id, so it may never change.
    expect(link('trip', 'rescue').id, '7f5aa6c4-415c-5864-84fd-089c072011f7');
    expect(link('trip', 'rescue', day: 9).id, link('trip', 'rescue').id);
  });

  test('another course or another trip has another id', () {
    final ids = {
      link('trip', 'rescue').id,
      link('trip', 'deep').id,
      link('side', 'rescue').id,
      link('rescue', 'trip').id,
    };
    expect(ids, hasLength(4));
  });
}
