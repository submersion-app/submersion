import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

/// Namespace of [tripCourseLinkId]. Frozen: a change would give every link of
/// a synced library a second row.
const String kTripCourseNamespace = '7e5ea556-1a11-4352-af4b-73d9123cc5ef';

/// The id of the link of [courseId] on [tripId], which are its identity.
///
/// Made from them so that two devices that put a course on a trip before they
/// sync write one row. Sync then orders their changes by clock, and a removal
/// on either names the other's row too. With an id of its own per device, the
/// copy that gave way stayed in that device's log, and a new device reading
/// it after the removal put the course back.
String tripCourseLinkId({required String tripId, required String courseId}) =>
    const Uuid().v5(kTripCourseNamespace, '$tripId|$courseId');

/// A course the diver put on a trip (issue #5913), and the days it runs
/// there. A course the diver only logged dives for on the trip has no link:
/// `TripCourse` joins the two.
class TripCourseLink extends Equatable {
  final String tripId;
  final String courseId;

  /// The chosen days, each a calendar day at local midnight, sorted and
  /// without repeats. Empty while none is chosen. Some may lie outside the
  /// trip's dates after the trip moved; those are kept and not shown.
  final List<DateTime> days;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TripCourseLink({
    required this.tripId,
    required this.courseId,
    this.days = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  String get id => tripCourseLinkId(tripId: tripId, courseId: courseId);

  TripCourseLink copyWith({
    String? tripId,
    String? courseId,
    List<DateTime>? days,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TripCourseLink(
    tripId: tripId ?? this.tripId,
    courseId: courseId ?? this.courseId,
    days: days ?? this.days,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [tripId, courseId, days, createdAt, updatedAt];
}
