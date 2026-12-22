import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/helpers/media_layout_aspect.dart';
import 'package:submersion/features/media/presentation/helpers/picker_asset_aspect.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_grid.dart';
import 'package:submersion/features/media/presentation/widgets/photo_picker_thumbnail.dart';
import 'package:submersion/shared/widgets/drag_select_grid_view.dart';

/// The tallest a Select Photos row aims for, on a wide pane, before it is
/// scaled to end flush with the pane.
const double kPhotoPickerRowHeight = 120;

/// How many squares across the grid had before its rows became justified.
const int _kOldSquareColumns = 4;

/// The height a row aims for across a pane [width] wide: the side the old
/// square tiles had, so a phone shows about as many photos as it did, and no
/// taller than [kPhotoPickerRowHeight] on a wide window.
double photoPickerRowHeight(double width) {
  final square =
      (width - Spacing.s4 * (_kOldSquareColumns - 1)) / _kOldSquareColumns;
  return square.clamp(kMediaThumbnailMinTileWidth, kPhotoPickerRowHeight);
}

/// The Select Photos gallery in justified rows (issue #5178): each photo or
/// video at its own shape, rows of a shared height, ending flush with the
/// pane, as the media library lays them out. It used to be four square
/// columns with every thumbnail squashed to fit.
///
/// A tile's shape comes from the asset's stored size, turned by its
/// orientation, until its thumbnail decodes; a thumbnail of a different
/// shape (a file read with no rotation applied, or no size at all) then
/// re-lays the grid at the shape it really has.
class PhotoPickerGrid extends StatefulWidget {
  const PhotoPickerGrid({
    super.key,
    required this.assets,
    required this.selectedIds,
    required this.alreadyLinkedIds,
    required this.onSelectionChanged,
    required this.onItemTap,
    this.gridKey,
  });

  final List<AssetInfo> assets;
  final Set<String> selectedIds;

  /// Shown dimmed with a link mark, and not selectable.
  final Set<String> alreadyLinkedIds;

  /// The grid's whole selection, as indices into [assets].
  final ValueChanged<Set<int>> onSelectionChanged;

  /// An index into [assets] tapped outside selection mode.
  final ValueChanged<int> onItemTap;

  /// Keys the drag-select grid, whose scroll offset and index-based
  /// selection belong to the list it was built with.
  final Key? gridKey;

  @override
  State<PhotoPickerGrid> createState() => _PhotoPickerGridState();
}

class _PhotoPickerGridState extends State<PhotoPickerGrid> {
  /// Shapes read from decoded thumbnails, by asset id, that differ from the
  /// one the asset's own size gives. Kept across album switches, since an
  /// asset's shape does not change with the album it is shown under.
  final Map<String, double> _learned = {};
  final Map<String, double> _pending = {};
  bool _flushScheduled = false;

  /// The last layout, kept while the pane's width and the tiles' shapes stay
  /// the same, because the grid delegate compares tables by identity.
  ({List<double> ratios, double width, JustifiedMediaTable table})? _layout;

  JustifiedMediaTable _tableFor(List<double> ratios, double width) {
    final cached = _layout;
    if (cached != null &&
        cached.width == width &&
        listEquals(cached.ratios, ratios)) {
      return cached.table;
    }
    final table = JustifiedMediaTable.build(
      sections: [JustifiedSection(headerExtents: const [], ratios: ratios)],
      paneWidth: width,
      targetHeight: photoPickerRowHeight(width),
      gap: Spacing.s4,
      inset: 0,
      minTileWidth: kMediaThumbnailMinTileWidth,
    );
    _layout = (ratios: ratios, width: width, table: table);
    return table;
  }

  /// Notes [asset]'s decoded thumbnail [size] when its shape differs from
  /// the one the grid laid it out at. Reports from one frame go out
  /// together, so a screenful of thumbnails re-lays the grid once.
  void _learn(AssetInfo asset, Size size) {
    final known = _pending[asset.id] ?? _learned[asset.id];
    final raw = known ?? pickerAssetRawAspect(asset);
    if (!decodedAspectDiffers(raw, size)) return;
    _pending[asset.id] = size.width / size.height;
    if (_flushScheduled) return;
    _flushScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _flushScheduled = false;
        if (!mounted || _pending.isEmpty) return;
        setState(() {
          _learned.addAll(_pending);
          _pending.clear();
        });
      })
      ..ensureVisualUpdate();
  }

  Set<int> _indicesOf(Set<String> ids) => {
    for (var i = 0; i < widget.assets.length; i++)
      if (ids.contains(widget.assets[i].id)) i,
  };

  @override
  Widget build(BuildContext context) {
    final assets = widget.assets;
    final ratios = [
      for (final asset in assets)
        pickerAssetLayoutRatio(asset, learned: _learned[asset.id]),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final table = _tableFor(ratios, constraints.maxWidth - 2 * Spacing.s4);
        return DragSelectGridView<AssetInfo>(
          key: widget.gridKey,
          items: assets,
          startInSelectionMode: widget.selectedIds.isNotEmpty,
          initialSelection: _indicesOf(widget.selectedIds),
          disabledIndices: _indicesOf(widget.alreadyLinkedIds),
          onSelectionChanged: widget.onSelectionChanged,
          // The page derives selection mode from its own selection count.
          onSelectionModeChanged: (_) {},
          onItemTap: widget.onItemTap,
          padding: const EdgeInsets.all(Spacing.s4),
          gridDelegate: JustifiedMediaGridDelegate(table),
          itemBuilder: (context, asset, isSelected) => PhotoPickerThumbnail(
            asset: asset,
            isSelected: isSelected,
            alreadyLinked: widget.alreadyLinkedIds.contains(asset.id),
            onDecodedSize: (size) => _learn(asset, size),
          ),
        );
      },
    );
  }
}
