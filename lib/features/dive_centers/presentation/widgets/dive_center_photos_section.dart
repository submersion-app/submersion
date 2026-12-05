import 'package:flutter/material.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/helpers/dive_center_photo_import_helper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_layout_aspect.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_launcher.dart';
import 'package:submersion/features/media/presentation/providers/dive_center_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/widgets/dive_photos_card.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_block.dart';
import 'package:submersion/features/media/presentation/widgets/justified_row_packer.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/selectable_list_scope.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/selection/selection_state.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';

/// The dive center page's Photos card (issue #1744): the diver's own
/// pictures of the center (the shop, the boats, the team), each a link to
/// the original. Photos taken on dives with the center live in the Media
/// from dives card instead.
///
/// Drawn as the Media from dives card is: one justified row of the newest,
/// "Show all" for the rest, each photo keeping its shape. In the page's
/// sitting ([editing]) photos added and unlinked are held until Save, an
/// unlink asking nothing, and a closed card shows what a sitting holds
/// ([shown]). It offers nothing that changes the photos outside the open
/// card.
class DiveCenterPhotosSection extends ConsumerStatefulWidget {
  const DiveCenterPhotosSection({
    super.key,
    required this.center,
    this.editing,
    this.shown,
  });

  final DiveCenter center;

  /// The sitting photos are held in: the Photos card's editor.
  final EditSession<DiveCenter>? editing;

  /// The sitting whose photos a closed card shows.
  final EditSession<DiveCenter>? shown;

  @override
  ConsumerState<DiveCenterPhotosSection> createState() =>
      _DiveCenterPhotosSectionState();
}

class _DiveCenterPhotosSectionState
    extends ConsumerState<DiveCenterPhotosSection> {
  final SelectionController _selection = SelectionController();

  /// Page state only: every visit opens on the strip.
  bool _expanded = false;

  /// A browser shows the photos it can and links none (issue #4121).
  bool get _canAttach => ref.watch(deviceCapabilitiesProvider).mediaAttach;

  /// Whether a change may be made: only in the open card.
  bool get _canAct => widget.editing != null;

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  Future<void> _addPhotos() async {
    final editing = widget.editing;
    if (editing == null) return;
    await DiveCenterPhotoImportHelper.holdPhotosInSitting(
      context: context,
      ref: ref,
      session: editing,
    );
  }

  Future<BulkActionOutcome> _unlinkSelected() async {
    final ids = _selection.value.checkedIds.toSet();
    final editing = widget.editing;
    // Outside the open card nothing changes, however the selection began.
    if (ids.isEmpty || editing == null) return BulkActionOutcome.cancelled;
    // Asks nothing: Cancel brings them back.
    unlinkMediaInSitting(editing, ids);
    return BulkActionOutcome.completed;
  }

  @override
  Widget build(BuildContext context) {
    final sitting = widget.editing ?? widget.shown;
    if (sitting == null) return _buildStored(context, null);
    return ListenableBuilder(
      listenable: sitting,
      builder: (context, _) => _buildStored(context, sitting),
    );
  }

  Widget _buildStored(BuildContext context, EditSession<DiveCenter>? sitting) {
    final stored = ref.watch(mediaForDiveCenterProvider(widget.center.id));
    // The sitting's photos (those it unlinked gone, those it added in),
    // newest first.
    final photosAsync = stored.whenData(
      (rows) => (sitting == null ? rows : mediaInSitting(sitting, rows))
          .reversed
          .toList(),
    );
    final visibleIds =
        photosAsync.value?.map((m) => m.id).toList() ?? const <String>[];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(photosAsync, (rows) => rows.map((m) => m.id));
      }
    });
    return SelectableListScope(
      controller: _selection,
      selectableIds: visibleIds,
      child: ValueListenableBuilder<SelectionState>(
        valueListenable: _selection,
        builder: (context, selection, _) =>
            _buildCard(context, photosAsync, selection),
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    AsyncValue<List<MediaItem>> photosAsync,
    SelectionState selection,
  ) {
    final l10n = context.l10n;
    // The first layout waits for the learned shapes, as the dive photos
    // card's does, so a photo stored sideways never lays out wide and jumps.
    final learned = ref.watch(mediaLearnedAspectsProvider).value;
    final photos = learned == null ? null : photosAsync.value;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final ratios = photos == null
                ? null
                : mediaLayoutRatios(photos, learned!);
            final hasMore =
                !_expanded &&
                ratios != null &&
                ratios.length > _firstRowCount(ratios, constraints.maxWidth);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selection.isActive)
                  SelectionAppBar(
                    controller: _selection,
                    selectableIds: photos?.map((m) => m.id).toList() ?? [],
                    shell: SelectionBarShell.pane,
                    onDelete: null,
                    actions: [
                      if (_canAct)
                        BulkAction(
                          id: 'unlink',
                          icon: Icons.link_off,
                          label: l10n.media_diveMediaSection_unlinkButton,
                          onInvoke: _unlinkSelected,
                        ),
                    ],
                  )
                else
                  _header(context, photos ?? const [], hasMore),
                const SizedBox(height: Spacing.s12),
                _body(context, photosAsync, photos, ratios, selection),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context, List<MediaItem> photos, bool hasMore) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.photo_library_outlined, color: colorScheme.primary),
        const SizedBox(width: Spacing.s8),
        Expanded(
          child: Text(
            l10n.diveCenters_photos_title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (_expanded || hasMore)
          TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(
              _expanded
                  ? l10n.media_siteDivePhotos_showLess
                  : l10n.media_siteDivePhotos_showAll,
            ),
          ),
        if (_canAttach && _canAct && photos.isNotEmpty)
          IconButton(
            key: const ValueKey('enter_selection'),
            icon: Icon(Icons.checklist, color: colorScheme.primary),
            visualDensity: VisualDensity.compact,
            tooltip: l10n.common_selection_enterTooltip,
            onPressed: _selection.enterExplicit,
          ),
        RecordCardPencil(cardTitle: l10n.diveCenters_photos_title),
        if (_canAttach && _canAct)
          IconButton(
            key: const ValueKey('dive_center_photos_add'),
            icon: Icon(Icons.add_photo_alternate, color: colorScheme.primary),
            tooltip: l10n.diveCenters_photos_add,
            onPressed: _addPhotos,
          ),
      ],
    );
  }

  /// How many of [ratios] the strip's one row holds across [width].
  static int _firstRowCount(List<double> ratios, double width) {
    if (ratios.isEmpty || width <= 0) return 0;
    return packJustifiedRows(
      ratios: ratios,
      paneWidth: width,
      targetHeight: kDivePhotoRowHeight,
      gap: kDivePhotoGap,
      minTileWidth: kMediaThumbnailMinTileWidth,
    ).first.count;
  }

  Widget _body(
    BuildContext context,
    AsyncValue<List<MediaItem>> async,
    List<MediaItem>? photos,
    List<double>? ratios,
    SelectionState selection,
  ) {
    final l10n = context.l10n;
    if (photos != null && photos.isEmpty) {
      return MediaEmptyState(
        icon: Icons.photo_camera_outlined,
        message: l10n.diveCenters_photos_empty,
      );
    }
    if (photos != null && ratios != null) {
      final settings = ref.watch(unitFormatterProvider).settings;
      return JustifiedMediaBlock(
        ratios: ratios,
        rowHeight: kDivePhotoRowHeight,
        gap: kDivePhotoGap,
        maxRows: _expanded ? null : 1,
        cellBuilder: (context, cell) {
          final item = photos[cell.index];
          return GestureDetector(
            key: ValueKey(item.id),
            onTap: () => selection.isActive
                ? _selection.toggle(item.id)
                : openMediaViewer(
                    context,
                    photos,
                    item.id,
                    unlinkScope: ViewerUnlinkScope.diveCenter,
                  ),
            child: MediaThumbnailTile(
              item: item,
              settings: settings,
              isSelectionMode: selection.isActive,
              isSelected: selection.checkedIds.contains(item.id),
              semanticsLabel: l10n.diveCenters_photos_photoLabel,
              targetSize: mediaThumbnailDecodeTarget(cell.size),
              onImageSize: (size) => ref
                  .read(mediaLearnedAspectsProvider.notifier)
                  .report(item, size),
            ),
          );
        },
      );
    }
    if (async.hasError) {
      return Text(
        l10n.media_diveMediaSection_errorLoading,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.error,
        ),
      );
    }
    return const SizedBox(
      height: kDivePhotoRowHeight,
      child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
    );
  }
}
