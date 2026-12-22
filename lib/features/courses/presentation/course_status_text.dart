import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A course's status in words on [today] (see courseTodayProvider), so the
/// status and the timing beside it agree.
class CourseStatusText {
  CourseStatusText(this._l10n, this._course, {required DateTime today})
    : _daysUntilStart = _course.daysUntilStartFrom(today);

  final AppLocalizations _l10n;
  final Course _course;
  final int? _daysUntilStart;

  bool get isUpcoming => !_course.isCompleted && (_daysUntilStart ?? 0) > 0;

  /// Upcoming, In Progress or Completed.
  String get status {
    if (_course.isCompleted) return _l10n.courses_status_completed;
    if (_course.isUndated) return _l10n.trips_list_undatedSection;
    return isUpcoming
        ? _l10n.courses_status_upcoming
        : _l10n.courses_status_inProgress;
  }

  /// How long a completed course took, when a course starts, or how many
  /// days ago it started. Null for a course completed before its start date.
  String? get timing {
    if (_course.isCompleted) {
      final days = _course.durationDays;
      return days == null ? null : _l10n.courses_status_durationDays(days);
    }
    if (_daysUntilStart == null) return null;
    return _daysUntilStart >= 0
        ? _l10n.courses_status_startsIn(_daysUntilStart)
        : _l10n.courses_status_daysSinceStart(-_daysUntilStart);
  }

  /// The start [date], as a start to come or one that has passed.
  String start(String date) => _course.startDate == null
      ? _l10n.trips_list_datesNotSet
      : isUpcoming
      ? _l10n.courses_card_starts(date)
      : _l10n.courses_card_started(date);
}
