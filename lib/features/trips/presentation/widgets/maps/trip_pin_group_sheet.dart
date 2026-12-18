import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The most of the screen the sheet takes: a badge can hold hundreds of
/// trips, and the map stays in view above it.
const double _maxHeightFraction = 0.6;

/// Lists the trips a world map badge stands for (issue #5886), newest first
/// with trips not dated yet after them, and reports the one chosen. A list
/// built as it scrolls, so a badge of several hundred trips to a home
/// quarry opens at once.
Future<void> showTripPinGroupSheet(
  BuildContext context, {
  required List<Trip> trips,
  required ValueChanged<Trip> onChoose,
}) async {
  final ordered = [...trips]
    ..sort((a, b) {
      final aStart = a.startDate, bStart = b.startDate;
      if (aStart == null || bStart == null) {
        return (aStart == null ? 1 : 0) - (bStart == null ? 1 : 0);
      }
      return bStart.compareTo(aStart);
    });
  final chosen = await showModalBottomSheet<Trip>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _maxHeightFraction,
      ),
      child: _TripPinGroupList(trips: ordered),
    ),
  );
  if (chosen != null) onChoose(chosen);
}

class _TripPinGroupList extends ConsumerWidget {
  const _TripPinGroupList({required this.trips});

  final List<Trip> trips;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: Text(
            l10n.trips_worldMap_tripGroup(trips.length),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Flexible(
          child: ListView.builder(
            key: const Key('trip-pin-group-sheet'),
            shrinkWrap: true,
            itemCount: trips.length,
            itemBuilder: (context, index) {
              final trip = trips[index];
              return ListTile(
                key: Key('trip-pin-group-item-${trip.id}'),
                leading: Icon(
                  trip.isLiveaboard ? Icons.sailing : Icons.flight_takeoff,
                ),
                title: Text(trip.name),
                subtitle: Text(
                  trip.hasDates
                      ? '${units.formatDate(trip.startDate)}'
                            ' - ${units.formatDate(trip.endDate)}'
                      : l10n.trips_list_datesNotSet,
                ),
                onTap: () => Navigator.of(context).pop(trip),
              );
            },
          ),
        ),
      ],
    );
  }
}
