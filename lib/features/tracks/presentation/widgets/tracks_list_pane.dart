import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_track_list_tile.dart';
import 'package:submersion/features/nav_track/presentation/widgets/nav_track_list_row.dart';
import 'package:submersion/features/tracks/domain/track_kind.dart';
import 'package:submersion/features/tracks/domain/track_list_item.dart';
import 'package:submersion/features/tracks/presentation/providers/tracks_providers.dart';
import 'package:submersion/features/tracks/presentation/track_item_location.dart';
import 'package:submersion/features/tracks/presentation/widgets/track_kind_badge.dart';
import 'package:submersion/features/tracks/presentation/widgets/tracks_list_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';
import 'package:submersion/shared/widgets/hold_to_edit/open_for_edit.dart';

/// The merged list: header first, then one row per track, each the row its
/// own feature already draws, badged with its kind.
///
/// A builder list, never a plain one: GPS rows carry live map thumbnails,
/// and a non-builder list would build one per track on first paint.
class TracksListPane extends ConsumerWidget {
  const TracksListPane({
    super.key,
    required this.selectedKey,
    required this.onTap,
    this.onMatch,
    this.onDelete,
    this.showControls = true,
  });

  final String? selectedKey;
  final ValueChanged<TrackListItem> onTap;
  final VoidCallback? onMatch;
  final ValueChanged<TrackListItem>? onDelete;
  final bool showControls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(tracksListProvider);
    final items = itemsAsync.value ?? const <TrackListItem>[];
    final units = ref.watch(unitFormatterProvider);
    final delete = onDelete;
    final highlightedKey = ref.watch(highlightedTrackKeyProvider);
    final header = TracksListHeader(
      showControls: showControls,
      // Only once loaded: a cold open must not flash the empty state.
      isEmpty: itemsAsync.hasValue && items.isEmpty,
      onMatch: onMatch,
    );

    // Checked through hasValue rather than the loading and error states
    // alone: the list re-enters loading on every track change, and a
    // spinner or an error belongs only to the very first load (#2819).
    if (!itemsAsync.hasValue) {
      return ListView(
        children: [
          header,
          Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: itemsAsync.hasError
                  ? Text(context.l10n.common_error_tryAgain)
                  : const CircularProgressIndicator(),
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      itemCount: items.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return header;
        final item = items[index - 1];
        final selected = item.selectionKey == selectedKey;
        // Only while the map has no pick of its own: both fill a row the same
        // way, and the list must never show two marked rows.
        final isHighlighted =
            selectedKey == null && item.selectionKey == highlightedKey;
        // Keyed by selection key: a recycled unkeyed GPS row keeps the
        // previous track's thumbnail camera.
        final row = switch (item) {
          GpsTrackItem(:final track) => GpsTrackListTile(
            key: ValueKey(item.selectionKey),
            track: track,
            selected: selected,
            isHighlighted: isHighlighted,
            onTap: () => onTap(item),
            onDelete: delete == null ? null : () => delete(item),
            kindBadge: TrackKindBadge(TrackKind.gps),
          ),
          UnderwaterTrackItem(:final track) => NavTrackListRow(
            key: ValueKey(item.selectionKey),
            route: track,
            units: units,
            selected: selected,
            isHighlighted: isHighlighted,
            onTap: () => onTap(item),
            onDelete: delete == null ? null : () => delete(item),
            kindBadge: TrackKindBadge(TrackKind.underwater),
          ),
        };
        // Track pages keep no edit pane beside the list (the map's info card
        // only shows), so every row opens its track for editing on a hold.
        return HoldToEdit(
          key: ValueKey('hold-${item.selectionKey}'),
          onEdit: () => openForEdit(
            context,
            ref,
            trackLocationOf(item),
            // Marked on the list when the diver comes back, as a tap marks
            // it (issue #4024), once the hold really opens the track.
            onLeave: () =>
                ref.read(highlightedTrackKeyProvider.notifier).state =
                    item.selectionKey,
          ),
          child: row,
        );
      },
    );
  }
}
