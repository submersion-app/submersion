import 'package:equatable/equatable.dart';

/// A course the diver put on a trip (issue #5913), and the days it runs
/// there. A course the diver only logged dives for on the trip has no link:
/// `TripCourse` joins the two.
class TripCourseLink extends Equatable {
  final String id;
  final String tripId;
  final String courseId;

  /// The chosen days, each a calendar day at local midnight, sorted and
  /// without repeats. Empty while none is chosen. Some may lie outside the
  /// trip's dates after the trip moved; those are kept and not shown.
  final List<DateTime> days;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TripCourseLink({
    required this.id,
    required this.tripId,
    required this.courseId,
    this.days = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  TripCourseLink copyWith({
    String? id,
    String? tripId,
    String? courseId,
    List<DateTime>? days,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TripCourseLink(
    id: id ?? this.id,
    tripId: tripId ?? this.tripId,
    courseId: courseId ?? this.courseId,
    days: days ?? this.days,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [id, tripId, courseId, days, createdAt, updatedAt];
}
