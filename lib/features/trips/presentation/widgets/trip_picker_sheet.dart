import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_choice_sections.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A bottom sheet for picking one of the diver's trips.
///
/// Given a [diveDate], the trips whose dates cover that day come first,
/// under a heading of their own (issue #5245). A long list offers a search
/// by name or place, so a diver with hundreds of trips finds one without
/// scrolling through them all.
class TripPickerSheet extends ConsumerStatefulWidget {
  final ScrollController scrollController;
  final Trip? selectedTrip;
  final ValueChanged<Trip> onTripSelected;
  final VoidCallback onCreateNewTrip;

  /// The day of the dive the trip is picked for, if there is one.
  final DateTime? diveDate;

  /// Trips the item being assigned is already packed for (issue #2654). Each
  /// is marked "Already packed" and cannot be picked, since packing it again
  /// would change nothing.
  final Set<String> packedTripIds;

  /// What marks the trips of [packedTripIds] when it is not gear being
  /// packed; "Already packed" when null.
  final String? packedLabel;

  /// Offers only trips with dates: a dive is never put on a trip not dated
  /// yet (issue #5287). Gear can be packed for one, so it is off by default.
  final bool datedOnly;

  const TripPickerSheet({
    super.key,
    required this.scrollController,
    required this.selectedTrip,
    required this.onTripSelected,
    required this.onCreateNewTrip,
    this.diveDate,
    this.packedTripIds = const {},
    this.packedLabel,
    this.datedOnly = false,
  });

  @override
  ConsumerState<TripPickerSheet> createState() => _TripPickerSheetState();
}

class _TripPickerSheetState extends ConsumerState<TripPickerSheet> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allTripsAsync = ref.watch(allTripsProvider);
    final tripsAsync = widget.datedOnly
        ? allTripsAsync.whenData(
            (trips) => [
              for (final t in trips)
                if (t.hasDates) t,
            ],
          )
        : allTripsAsync;
    final theme = Theme.of(context);

    return Column(
      children: [
        // Handle bar
        Container(
          margin: const EdgeInsets.only(top: 12),
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(2),
          ),
        ),

        // Title and add button
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.l10n.trips_picker_sheetTitle,
                style: theme.textTheme.titleLarge,
              ),
              TextButton.icon(
                onPressed: widget.onCreateNewTrip,
                icon: const Icon(Icons.add),
                label: Text(context.l10n.trips_picker_newTrip),
              ),
            ],
          ),
        ),
        if (tripSearchOffered(tripsAsync.value?.length ?? 0))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              controller: _search,
              onChanged: (text) => setState(() => _query = text),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: context.l10n.trips_picker_searchHint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        const Divider(height: 1),

        // Trip list
        Expanded(
          child: tripsAsync.when(
            data: (trips) =>
                trips.isEmpty ? _buildEmpty(context) : _buildList(trips),
            loading: () => const Center(child: CircularProgressIndicator()),
            // The repository logs the failure; the diver gets a plain line.
            error: (_, _) =>
                Center(child: Text(context.l10n.trips_picker_error)),
          ),
        ),
      ],
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.flight_takeoff,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.trips_picker_empty_title,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: widget.onCreateNewTrip,
            icon: const Icon(Icons.add),
            label: Text(context.l10n.trips_picker_empty_createButton),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<Trip> trips) {
    final l10n = context.l10n;
    final sections = tripChoiceSections(
      trips,
      day: widget.diveDate,
      query: _query,
    );
    if (sections.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.trips_picker_noSearchMatches,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    // Headings only when there is something to set apart: with no trip on
    // the dive's date the list reads as it always has.
    final headed = sections.covering.isNotEmpty;
    final rows = <_Row>[
      if (headed) _HeadingRow(l10n.trips_picker_section_diveDate),
      ...sections.covering.map(_TripRow.new),
      if (headed && sections.others.isNotEmpty)
        _HeadingRow(l10n.trips_picker_section_otherTrips),
      ...sections.others.map(_TripRow.new),
    ];
    return ListView.builder(
      controller: widget.scrollController,
      itemCount: rows.length,
      itemBuilder: (context, index) => switch (rows[index]) {
        _TripRow(:final trip) => _TripTile(
          trip: trip,
          selected: widget.selectedTrip?.id == trip.id,
          packed: widget.packedTripIds.contains(trip.id),
          packedLabel: widget.packedLabel,
          onTap: () => widget.onTripSelected(trip),
        ),
        _HeadingRow(:final text) => _SectionHeading(text),
      },
    );
  }
}

/// One line of the trip list: a heading or a trip.
sealed class _Row {
  const _Row();
}

class _HeadingRow extends _Row {
  const _HeadingRow(this.text);

  final String text;
}

class _TripRow extends _Row {
  const _TripRow(this.trip);

  final Trip trip;
}

/// A heading over a part of the trip list.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

/// One trip in the list: its name and dates, marked when it is the one
/// picked or when the item is already packed for it.
class _TripTile extends ConsumerWidget {
  const _TripTile({
    required this.trip,
    required this.selected,
    required this.packed,
    required this.packedLabel,
    required this.onTap,
  });

  final Trip trip;
  final bool selected;
  final bool packed;
  final String? packedLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final units = ref.watch(unitFormatterProvider);
    final start = units.formatDate(trip.startDate);
    final end = units.formatDate(trip.endDate);
    // A trip not dated yet, offered for packing gear (issue #5287).
    final dates = trip.hasDates ? '$start - $end' : l10n.trips_list_datesNotSet;

    // An undated trip has no strings of its own: its name, Dates not set,
    // and Already packed when it is, with selected told by the node.
    final mark = packedLabel ?? l10n.trips_picker_alreadyPacked;
    final tripLabel = !trip.hasDates || (packed && packedLabel != null)
        ? [trip.name, dates, if (packed) mark].join(', ')
        : packed
        ? l10n.trips_picker_tileSemanticsPacked(trip.name, start, end)
        : selected
        ? l10n.trips_picker_tileSemanticsSelected(trip.name, start, end)
        : l10n.trips_picker_tileSemantics(trip.name, start, end);

    return Semantics(
      label: tripLabel,
      selected: !trip.hasDates && selected ? true : null,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: selected
              ? colorScheme.primary
              : colorScheme.primaryContainer,
          child: Icon(
            trip.isLiveaboard ? Icons.sailing : Icons.flight_takeoff,
            color: selected
                ? colorScheme.onPrimary
                : colorScheme.onPrimaryContainer,
          ),
        ),
        title: Text(trip.name),
        subtitle: packed
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [Text(dates), Text(mark)],
              )
            : Text(dates),
        isThreeLine: packed,
        // A disabled tile greys itself from the theme and ignores taps.
        enabled: !packed,
        trailing: packed
            ? Icon(packedLabel == null ? Icons.luggage_outlined : Icons.check)
            : selected
            ? Icon(Icons.check_circle, color: colorScheme.primary)
            : null,
        onTap: onTap,
      ),
    );
  }
}
