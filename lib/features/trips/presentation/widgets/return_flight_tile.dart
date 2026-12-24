import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The trip's return flight as a row that opens its picker, with a button
/// to clear it: in the trip header's editor, and on the itinerary day that
/// carries the flight (issue #5837).
class ReturnFlightTile extends ConsumerWidget {
  const ReturnFlightTile({
    super.key,
    required this.flight,
    this.timeOnly = false,
    required this.onTap,
    required this.onClear,
  });

  /// Wall-clock-as-UTC, as the trip stores it; null when none is set.
  final DateTime? flight;

  /// Leaves the date out, where the row sits on the flight's own day.
  final bool timeOnly;

  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final flight = this.flight;
    return ListTile(
      leading: const Icon(Icons.flight_land),
      title: Text(l10n.trips_edit_label_returnFlight),
      subtitle: Text(
        // The diver's time format, not the platform's (#1512).
        switch (flight) {
          null => l10n.trips_edit_returnFlightNotSet,
          final at when timeOnly => units.formatTime(at),
          final at => '${units.formatDate(at)}, ${units.formatTime(at)}',
        },
      ),
      trailing: flight == null
          ? const Icon(Icons.edit)
          : IconButton(
              tooltip: l10n.trips_edit_returnFlightClear,
              icon: const Icon(Icons.clear),
              onPressed: onClear,
            ),
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
    );
  }
}
