import 'package:flutter/material.dart';

import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_strip_tiles.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_launcher.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';

/// Opens the viewer over [items] at [initialId]; [openMediaViewer] in the
/// app, a recorder in tests.
typedef SpeciesViewerOpener =
    void Function(
      BuildContext context,
      List<MediaItem> items,
      String initialId, {
      Duration? initialVideoPosition,
    });

void _openViewer(
  BuildContext context,
  List<MediaItem> items,
  String initialId, {
  Duration? initialVideoPosition,
}) => openMediaViewer(
  context,
  items,
  initialId,
  initialVideoPosition: initialVideoPosition,
  unlinkScope: ViewerUnlinkScope.dive,
);

/// Side of a strip tile.
const kSpeciesStripTile = 96.0;

/// Every crop of a species under its hero (issue #5027), the cover first,
/// then newest first, then the tagged photos with no crop. A tap opens the
/// photo, or the video at the animal's moment; a long press (or a right
/// click) makes a tile the cover, or removes the cover, while the cover
/// callbacks are given. A locked page gives none (issue #5916), and the
/// tiles then only open their photos.
class SpeciesCropStrip extends StatelessWidget {
  const SpeciesCropStrip({
    super.key,
    required this.crops,
    required this.uncropped,
    required this.media,
    this.coverIdentificationId,
    this.coverMediaId,
    this.onSetCover,
    this.onClearCover,
    this.openViewer = _openViewer,
  });

  final List<SpeciesCrop> crops;

  /// Tagged media with no crop of this species, newest first.
  final List<MediaItem> uncropped;

  /// Every tagged media item of the species, what the viewer pages through.
  final List<MediaItem> media;
  final String? coverIdentificationId;
  final String? coverMediaId;

  /// Makes a tile the cover; null while the cover can't be changed.
  final void Function(String mediaId, String? identificationId)? onSetCover;

  /// Removes the cover; null while the cover can't be changed.
  final VoidCallback? onClearCover;

  /// Whether a long press or a right click offers the cover menu.
  bool get _offersCoverMenu => onSetCover != null && onClearCover != null;
  final SpeciesViewerOpener openViewer;

  @override
  Widget build(BuildContext context) {
    if (crops.isEmpty && uncropped.isEmpty) return const SizedBox.shrink();
    final ordered = speciesStripEntries(
      crops: crops,
      uncropped: uncropped,
      coverMediaId: coverMediaId,
      coverIdentificationId: coverIdentificationId,
    );
    return SizedBox(
      height: kSpeciesStripTile,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: ordered.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) => _tile(context, ordered[index]),
      ),
    );
  }

  Widget _tile(BuildContext context, SpeciesStripEntry entry) {
    final l10n = context.l10n;
    return Semantics(
      button: true,
      label: l10n.marineLife_speciesDetail_openMedia,
      child: GestureDetector(
        key: ValueKey('species_strip_${entry.key}'),
        onTap: () => _open(context, entry),
        onLongPressStart: _offersCoverMenu
            ? (details) => _menu(context, entry, details.globalPosition)
            : null,
        onSecondaryTapUp: _offersCoverMenu
            ? (details) => _menu(context, entry, details.globalPosition)
            : null,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox.square(
            dimension: kSpeciesStripTile,
            child: SpeciesStripThumb(entry: entry),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, SpeciesStripEntry entry) {
    if (!media.any((m) => m.id == entry.mediaId)) return;
    final crop = entry.crop;
    final at = crop != null && crop.isVideo && crop.bestMs != null
        ? Duration(milliseconds: crop.bestMs!)
        : null;
    openViewer(context, media, entry.mediaId, initialVideoPosition: at);
  }

  Future<void> _menu(
    BuildContext context,
    SpeciesStripEntry entry,
    Offset at,
  ) async {
    final l10n = context.l10n;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromRect(
        at & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        if (entry.isCover)
          PopupMenuItem(
            value: false,
            child: Text(l10n.marineLife_speciesDetail_removeCover),
          )
        else
          PopupMenuItem(
            value: true,
            child: Text(l10n.marineLife_speciesDetail_useAsCover),
          ),
      ],
    );
    if (choice == true) {
      onSetCover?.call(entry.mediaId, entry.crop?.identificationId);
    } else if (choice == false) {
      onClearCover?.call();
    }
  }
}
