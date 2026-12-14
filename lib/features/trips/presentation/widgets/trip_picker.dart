import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_picker_sheet.dart';

export 'package:submersion/features/trips/presentation/widgets/trip_picker_sheet.dart'
    show TripPickerSheet;

const _createNewTripSentinel = '__create_new_trip__';

/// A widget for selecting a trip, with optional auto-suggest based on date
class TripPicker extends ConsumerStatefulWidget {
  final Trip? selectedTrip;
  final DateTime? diveDate;
  final ValueChanged<Trip?> onTripSelected;

  const TripPicker({
    super.key,
    this.selectedTrip,
    this.diveDate,
    required this.onTripSelected,
  });

  @override
  ConsumerState<TripPicker> createState() => _TripPickerState();
}

class _TripPickerState extends ConsumerState<TripPicker> {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            child: Icon(
              Icons.flight_takeoff,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
          title: Text(
            widget.selectedTrip?.name ?? context.l10n.trips_picker_noSelection,
          ),
          subtitle: widget.selectedTrip != null
              ? Text(_formatTripDates(widget.selectedTrip!))
              : Text(context.l10n.trips_picker_hint),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.selectedTrip != null)
                IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () => widget.onTripSelected(null),
                  tooltip: context.l10n.trips_picker_clearTooltip,
                ),
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: () => _showTripPickerSheet(context),
        ),
        if (widget.diveDate != null && widget.selectedTrip == null)
          _buildSuggestedTrip(),
      ],
    );
  }

  String _formatTripDates(Trip trip) {
    final units = ref.watch(unitFormatterProvider);
    if (!trip.hasDates) return context.l10n.trips_list_datesNotSet;
    return '${units.formatDate(trip.startDate)} - ${units.formatDate(trip.endDate)}';
  }

  Widget _buildSuggestedTrip() {
    final suggestedTripAsync = ref.watch(tripForDateProvider(widget.diveDate!));

    return suggestedTripAsync.when(
      data: (suggestedTrip) {
        if (suggestedTrip == null) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsetsDirectional.only(start: 56, top: 4),
          child: Semantics(
            button: true,
            label: context.l10n.trips_picker_suggestedSemantics(
              suggestedTrip.name,
            ),
            child: InkWell(
              onTap: () => widget.onTripSelected(suggestedTrip),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.l10n.trips_picker_suggestedPrefix(
                        suggestedTrip.name,
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => widget.onTripSelected(suggestedTrip),
                    child: Text(context.l10n.trips_picker_suggestedUse),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Future<void> _showTripPickerSheet(BuildContext context) async {
    final result = await showModalBottomSheet<String>(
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
          // A dive is never put on a trip not dated yet (issue #5287).
          datedOnly: true,
          selectedTrip: widget.selectedTrip,
          diveDate: widget.diveDate,
          onTripSelected: (trip) {
            Navigator.of(sheetContext).pop();
            widget.onTripSelected(trip);
          },
          onCreateNewTrip: () {
            Navigator.of(sheetContext).pop(_createNewTripSentinel);
          },
        ),
      ),
    );

    if (result == _createNewTripSentinel && context.mounted) {
      final tripId = await context.push<String>('/trips/new');
      if (tripId != null && mounted) {
        final trip = await ref.read(tripRepositoryProvider).getTripById(tripId);
        if (trip != null && mounted) {
          widget.onTripSelected(trip);
        }
      }
    }
  }
}
