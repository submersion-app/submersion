import 'package:flutter/material.dart';

import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/data/services/trip_visibility_rerate_service.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_rerate.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(TripVisibilityReRateService);

/// The service the re-rate offer reads and writes through.
final tripVisibilityReRateServiceProvider =
    Provider<TripVisibilityReRateService>(
      (ref) => TripVisibilityReRateService(),
    );

/// After a trip save, offers to re-rate the dives whose visibility was a
/// chip on the scale the trip lent before (issue #5543). Nothing shows when
/// the scale its dives read on did not change, or no dive has such a chip.
///
/// Best effort, after the save has succeeded: a failure is logged, never
/// reported as a failed save. Reads through the scope's container, which
/// outlives the page, so a page closed mid-offer only drops the dialog.
Future<void> offerVisibilityReRate(
  BuildContext context, {
  required Trip before,
  required Trip after,
  ScaffoldMessengerState? messenger,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final oldScale =
        before.visibilityScale ?? await _parentScale(container, before);
    final newScale =
        after.visibilityScale ?? await _parentScale(container, after);
    if (oldScale == newScale) return;
    final service = container.read(tripVisibilityReRateServiceProvider);
    final moves = await service.candidates(
      tripId: after.id,
      activeDiverId: await container.read(
        validatedCurrentDiverIdProvider.future,
      ),
      diverScales: container.read(settingsProvider).visibilityScales,
      oldTripScale: oldScale,
      newTripScale: newScale,
    );
    if (moves.isEmpty || !context.mounted) return;
    final units = container.read(unitFormatterProvider);
    final apply = await showDialog<bool>(
      context: context,
      builder: (dialogContext) =>
          _ReRateDialog(groups: groupReRateMoves(moves), units: units),
    );
    if (apply != true || !context.mounted) return;
    final l10n = context.l10n;
    await service.apply(moves);
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.trips_visibilityReRate_done(moves.length))),
    );
  } catch (e, stackTrace) {
    _log.error(
      'Re-rating visibility after saving trip ${after.id} failed',
      error: e,
      stackTrace: stackTrace,
    );
  }
}

/// The scale [trip]'s valid parent lends it, or null.
Future<VisibilityScale?> _parentScale(
  ProviderContainer container,
  Trip trip,
) async {
  final parentId = trip.parentTripId;
  if (parentId == null || parentId == trip.id) return null;
  final parent = await container.read(tripByIdProvider(parentId).future);
  if (parent == null || parent.parentTripId != null) return null;
  return parent.visibilityScale;
}

class _ReRateDialog extends StatelessWidget {
  const _ReRateDialog({required this.groups, required this.units});

  final List<ReRateGroup> groups;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.trips_visibilityReRate_title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.trips_visibilityReRate_body),
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.s8),
              child: Text(
                l10n.trips_visibilityReRate_line(
                  visibilityBandName(g.band, l10n),
                  formatVisibilityRange(g.from, l10n, units),
                  formatVisibilityRange(g.to, l10n, units),
                  g.count,
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.trips_visibilityReRate_keep),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.trips_visibilityReRate_apply),
        ),
      ],
    );
  }
}
