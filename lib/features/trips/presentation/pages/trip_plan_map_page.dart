import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/domain/services/trip_map_geometry.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_plan_map.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Pushes a planned trip's map full screen (issue #5886).
void showTripPlanMapPage(
  BuildContext context, {
  required Trip trip,
  required List<TripMapPoint> points,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TripPlanMapPage(trip: trip, points: points),
    ),
  );
}

/// A planned trip's map on its own page: it pans and zooms, a pin tap shows
/// the site's or port's name, and a badge lists the places it stands for.
class TripPlanMapPage extends StatefulWidget {
  const TripPlanMapPage({super.key, required this.trip, required this.points});

  final Trip trip;
  final List<TripMapPoint> points;

  /// Finds the name shown above the chosen pin, for tests.
  static const labelKey = Key('trip-plan-map-label');

  @override
  State<TripPlanMapPage> createState() => _TripPlanMapPageState();
}

class _TripPlanMapPageState extends State<TripPlanMapPage> {
  int? _selected;

  Future<void> _chooseFrom(List<int> group) async {
    final pins = tripMapPinPoints(widget.points);
    final chosen = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            child: Text(
              context.l10n.trips_planMap_placeGroup(group.length),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final i in group)
            ListTile(
              leading: Icon(pins[i].isStop ? Icons.flag : Icons.scuba_diving),
              title: Text(pins[i].label),
              onTap: () => Navigator.of(context).pop(i),
            ),
        ],
      ),
    );
    if (chosen != null && mounted) setState(() => _selected = chosen);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.trip.name)),
    body: TripPlanMap(
      points: widget.points,
      interactive: true,
      selectedIndex: _selected,
      onPinTap: (i) => setState(() => _selected = i),
      onGroupTap: _chooseFrom,
      selectedLabel: (pin) => Material(
        key: TripPlanMapPage.labelKey,
        elevation: 2,
        borderRadius: BorderRadius.circular(Radii.r8),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.s8,
            vertical: Spacing.s4,
          ),
          child: Text(
            pin.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ),
    ),
  );
}
