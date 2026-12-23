import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/editing/course_trips_sitting.dart';
import 'package:submersion/features/courses/presentation/widgets/course_trips_builder.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/presentation/providers/trip_course_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_picker_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const _uuid = Uuid();

/// What the trip picker closes with when the diver asks for a new trip.
const _newTrip = '';

/// The course page's Trips card open (issue #5913): each trip with Remove,
/// and Add trip, which opens the trip picker. A trip there only through the
/// course's dives is listed and not removed here. The days are chosen on
/// the trip.
class CourseTripsEditor extends ConsumerStatefulWidget {
  const CourseTripsEditor({super.key, required this.session});

  final EditSession<Course> session;

  @override
  ConsumerState<CourseTripsEditor> createState() => _CourseTripsEditorState();
}

class _CourseTripsEditorState extends ConsumerState<CourseTripsEditor> {
  late final _list = courseTripLinks(ref.read(tripCourseRepositoryProvider));

  EditSession<Course> get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _list.load(_session);
  }

  /// Adds the trip picked, or the one created from the picker, with no days.
  /// Trips not dated yet are offered: planning ahead is what this is for.
  Future<void> _add() async {
    final linked = {
      for (final l in _list.current(_session) ?? const <TripCourseLink>[])
        l.tripId,
    };
    var tripId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, scrollController) => TripPickerSheet(
          scrollController: scrollController,
          selectedTrip: null,
          packedTripIds: linked,
          packedLabel: context.l10n.courses_trips_alreadyAdded,
          onTripSelected: (trip) => Navigator.of(sheetContext).pop(trip.id),
          onCreateNewTrip: () => Navigator.of(sheetContext).pop(_newTrip),
        ),
      ),
    );
    if (tripId == _newTrip && mounted) {
      tripId = await context.push<String>('/trips/new');
    }
    if (tripId == null || tripId.isEmpty || _session.isDisposed) return;
    final links = _list.current(_session);
    if (links == null || links.any((l) => l.tripId == tripId)) return;
    final now = clock.now();
    _list.set(_session, [
      ...links,
      TripCourseLink(
        id: _uuid.v4(),
        tripId: tripId,
        courseId: _session.stored.id,
        createdAt: now,
        updatedAt: now,
      ),
    ]);
  }

  void _remove(String tripId) {
    final links = _list.current(_session);
    if (links == null) return;
    _list.set(_session, [
      for (final l in links)
        if (l.tripId != tripId) l,
    ]);
  }

  @override
  Widget build(BuildContext context) => CourseTripsBuilder(
    courseId: _session.stored.id,
    session: _session,
    builder: (context, trips) {
      final l10n = context.l10n;
      if (_list.current(_session) == null) {
        if (!_list.failed(_session)) {
          return const Padding(
            padding: EdgeInsets.all(Spacing.s16),
            child: Center(child: CircularProgressIndicator.adaptive()),
          );
        }
        return Row(
          children: [
            Expanded(child: Text(l10n.courses_trips_errorLoading)),
            TextButton(
              onPressed: () => _list.load(_session),
              child: Text(l10n.common_action_retry),
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in trips)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(entry.trip.name),
              subtitle: CourseTripDetails(entry: entry),
              trailing: entry.link == null
                  ? null
                  : IconButton(
                      key: Key('course-trip-remove-${entry.trip.id}'),
                      icon: const Icon(Icons.close),
                      tooltip: l10n.common_action_removeNamed(entry.trip.name),
                      onPressed: () => _remove(entry.trip.id),
                    ),
            ),
          TextButton.icon(
            key: const Key('course-trips-add'),
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: Text(l10n.courses_trips_add),
          ),
        ],
      );
    },
  );
}
