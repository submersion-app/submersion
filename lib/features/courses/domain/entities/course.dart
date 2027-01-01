import 'package:clock/clock.dart';
import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart'
    show calendarDaysBetween;

const Object _keepCourseValue = Object();

/// Represents a training course (e.g., "Advanced Open Water", "Rescue Diver")
class Course extends Equatable {
  final String id;
  final String diverId;
  final String name;

  /// A built-in agency's enum name or a custom agency id (issue #690).
  final String agency;
  final DateTime? startDate;
  final DateTime? completionDate;

  /// The single-instructor columns: since issue #5728 only the copy of the
  /// first Instructor in [instructors] that older versions read. Read
  /// [instructors] instead.
  final String? instructorId; // FK to buddy
  final String? instructorName; // Text fallback
  final String? instructorNumber; // Instructor cert number

  /// Everyone who taught the course, in order (issue #5728).
  final List<CourseInstructor> instructors;
  final String? certificationId; // FK to earned certification
  final String? location; // Dive center/shop

  /// What the diver paid for the course (issue #5912), in [costCurrency];
  /// null when not recorded.
  final double? cost;

  /// ISO 4217 code of [cost]; null means the diver's default currency.
  final String? costCurrency;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Course({
    required this.id,
    required this.diverId,
    required this.name,
    required this.agency,
    this.startDate,
    this.completionDate,
    this.instructorId,
    this.instructorName,
    this.instructorNumber,
    this.instructors = const [],
    this.certificationId,
    this.location,
    this.cost,
    this.costCurrency,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// Whether the course is completed
  bool get isCompleted => completionDate != null;

  /// Whether the course is still in progress. An upcoming course counts as
  /// in progress here: the lists know only these two groups.
  bool get isInProgress => completionDate == null;

  /// The day the lists place and show a course by: its start or, for a
  /// completed course with no recorded start, its completion. Null only for a
  /// course not dated yet.
  DateTime? get listedDate => startDate ?? completionDate;

  /// Whether this is a course being planned before its dates are known.
  bool get isUndated => !isCompleted && startDate == null;

  /// Every instructor's written name, joined (issue #5728); 'Unknown
  /// Instructor' when none is written.
  String get instructorDisplay {
    final names = [
      for (final e in instructors)
        if (e.name?.trim() case final name? when name.isNotEmpty) name,
    ];
    return names.isEmpty ? 'Unknown Instructor' : names.join(', ');
  }

  /// Duration of the course in days (null if in progress, or if the
  /// completion is before the start).
  ///
  /// Counted inclusively over calendar days: a course running May 27 → 29 is
  /// 3 training days (27, 28, 29), not 2.
  int? get durationDays {
    if (completionDate == null) return null;
    if (startDate == null) return null;
    final days = calendarDaysBetween(startDate!, completionDate!) + 1;
    return days > 0 ? days : null;
  }

  /// Calendar days from [today] until the course starts: 0 on the day,
  /// negative once it began.
  int? daysUntilStartFrom(DateTime today) =>
      startDate == null ? null : calendarDaysBetween(today, startDate!);

  /// Whether the course has yet to start on [today].
  bool isUpcomingOn(DateTime today) =>
      !isCompleted && (daysUntilStartFrom(today) ?? 0) > 0;

  /// Whether the course has yet to start.
  bool get isUpcoming => isUpcomingOn(clock.now());

  /// Create a copy with updated fields. [clearInstructor] drops the
  /// single-instructor values that are not given.
  Course copyWith({
    String? id,
    String? diverId,
    String? name,
    String? agency,
    Object? startDate = _keepCourseValue,
    DateTime? completionDate,
    String? instructorId,
    String? instructorName,
    String? instructorNumber,
    List<CourseInstructor>? instructors,
    String? certificationId,
    String? location,
    double? cost,
    String? costCurrency,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearInstructor = false,
  }) {
    return Course(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      name: name ?? this.name,
      agency: agency ?? this.agency,
      startDate: identical(startDate, _keepCourseValue)
          ? this.startDate
          : startDate as DateTime?,
      completionDate: completionDate ?? this.completionDate,
      instructorId:
          instructorId ?? (clearInstructor ? null : this.instructorId),
      instructorName:
          instructorName ?? (clearInstructor ? null : this.instructorName),
      instructorNumber:
          instructorNumber ?? (clearInstructor ? null : this.instructorNumber),
      instructors: instructors ?? this.instructors,
      certificationId: certificationId ?? this.certificationId,
      location: location ?? this.location,
      cost: cost ?? this.cost,
      costCurrency: costCurrency ?? this.costCurrency,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Create a copy with completionDate explicitly cleared
  Course clearCompletionDate({
    String? id,
    String? diverId,
    String? name,
    String? agency,
    DateTime? startDate,
    String? instructorId,
    String? instructorName,
    String? instructorNumber,
    List<CourseInstructor>? instructors,
    String? certificationId,
    String? location,
    double? cost,
    String? costCurrency,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Course(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      name: name ?? this.name,
      agency: agency ?? this.agency,
      startDate: startDate ?? this.startDate,
      completionDate: null,
      instructorId: instructorId ?? this.instructorId,
      instructorName: instructorName ?? this.instructorName,
      instructorNumber: instructorNumber ?? this.instructorNumber,
      instructors: instructors ?? this.instructors,
      certificationId: certificationId ?? this.certificationId,
      location: location ?? this.location,
      cost: cost ?? this.cost,
      costCurrency: costCurrency ?? this.costCurrency,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Create a new course with default values
  factory Course.empty(String diverId) {
    final now = DateTime.now();
    return Course(
      id: '',
      diverId: diverId,
      name: '',
      agency: CertificationAgency.padi.name,
      startDate: null,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    name,
    agency,
    startDate,
    completionDate,
    instructorId,
    instructorName,
    instructorNumber,
    instructors,
    certificationId,
    location,
    cost,
    costCurrency,
    notes,
    createdAt,
    updatedAt,
  ];
}
