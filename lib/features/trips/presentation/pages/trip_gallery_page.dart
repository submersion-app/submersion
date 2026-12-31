import 'package:flutter/material.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_media_import_helper.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_scan_in_sitting.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_gallery_justified_view.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_held_photos.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

/// Full gallery page showing all photos for a trip, in justified rows under
/// a header per dive (issue #5331), with the photos on the trip itself woven
/// between the dives under a header per day (issue #1746).
///
/// Its Scan follows the trip's lock, as a dive's fullscreen profile does
/// (issue #4527): handed the trip page's open sitting ([sitting]) it scans
/// into that sitting and shows what it holds; otherwise (a locked trip, or
/// opened by its address) it offers no Scan.
class TripGalleryPage extends ConsumerWidget {
  final String tripId;
  final String? initialMediaId;

  /// The trip page's sitting, when the gallery was pushed during one.
  final RecordEditController<Trip>? sitting;

  const TripGalleryPage({
    super.key,
    required this.tripId,
    this.initialMediaId,
    this.sitting,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sitting = this.sitting;
    if (sitting == null) {
      return _scaffold(context, ref, null);
    }
    // Followed, so the Scan goes when the sitting ends underneath.
    // A Consumer of its own, so the media watched are watched by the
    // element that rebuilds with the sitting.
    return ListenableBuilder(
      listenable: sitting,
      builder: (context, _) => Consumer(
        builder: (context, ref, _) => _scaffold(
          context,
          ref,
          sitting.isUnlocked ? sitting.session : null,
        ),
      ),
    );
  }

  Widget _scaffold(
    BuildContext context,
    WidgetRef ref,
    EditSession<Trip>? session,
  ) {
    final groupsAsync = ref.watch(mediaForTripProvider(tripId));

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.trips_gallery_appBar_title),
        actions: [
          // A browser links no media (issue #4121).
          if (session != null &&
              ref.watch(deviceCapabilitiesProvider).mediaAttach)
            IconButton(
              icon: const Icon(Icons.add_photo_alternate_outlined),
              tooltip: context.l10n.trips_photos_addPhotos,
              onPressed: () => TripMediaImportHelper.addPhotosInSitting(
                context,
                ref,
                session,
              ),
            ),
          // Photos are found by the trip's dates (issue #5287).
          if (session != null && session.working.hasDates)
            IconButton(
              icon: const Icon(Icons.photo_camera),
              tooltip: context.l10n.trips_gallery_tooltip_scan,
              onPressed: () => scanTripPhotosInSitting(context, ref, session),
            ),
        ],
      ),
      body: groupsAsync.when(
        data: (groups) {
          final held = session == null
              ? null
              : Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Spacing.s16,
                    Spacing.s16,
                    Spacing.s16,
                    0,
                  ),
                  child: TripHeldPhotos(session: session),
                );
          if (groups.isEmpty) {
            return held == null
                ? const _EmptyGallery()
                : Column(
                    children: [
                      held,
                      const Expanded(child: _EmptyGallery()),
                    ],
                  );
          }
          final content = TripGalleryJustifiedView(
            tripId: tripId,
            groups: groups,
          );
          return held == null
              ? content
              : Column(
                  children: [
                    held,
                    Expanded(child: content),
                  ],
                );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        // The repository logs the failure; the diver gets a plain line.
        error: (_, _) =>
            Center(child: Text(context.l10n.trips_gallery_error_loading)),
      ),
    );
  }
}

/// Empty state shown when no photos exist for the trip.
class _EmptyGallery extends StatelessWidget {
  const _EmptyGallery();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.photo_library_outlined,
              size: 80,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: Spacing.s16),
            Text(
              context.l10n.trips_gallery_empty_title,
              style: textTheme.titleLarge?.copyWith(
                color: colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Spacing.s8),
            Text(
              context.l10n.trips_gallery_empty_subtitle,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
