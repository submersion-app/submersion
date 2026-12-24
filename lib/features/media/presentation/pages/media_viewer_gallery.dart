part of 'media_viewer_page.dart';

/// The photo/video gallery using PhotoView for zoom support on photos.
class _PhotoGallery extends ConsumerStatefulWidget {
  final List<MediaItem> mediaList;
  final PageController pageController;
  final ValueChanged<int> onPageChanged;
  final bool showOverlay;

  /// The viewer's fullscreen mode, passed on to video pages.
  final bool fullscreen;

  /// A tap on a Lightroom-linked video in fullscreen, which has no player of
  /// its own to report play/pause.
  final VoidCallback onFullscreenTap;
  final ValueChanged<bool> onSetOverlay;

  /// A video's controls bar asks for its controls to be held up, or lets
  /// them go.
  final void Function(VideoPlayerController video, bool held)
  onVideoHoldChanged;
  final void Function(String mediaId, VideoPlayerController? controller)
  onVideoControllerChanged;

  /// The viewer's sound, which every video page plays at (issue #4817).
  final ViewerAudio audio;
  final int currentIndex;

  /// The viewer's people tag mode (issue #1745).
  final PeopleTagSession people;

  /// Whether paging by swipe is off: a sitting is stepped out of only
  /// through its check (issue #4527).
  final bool pagingLocked;

  /// Whether a video's fish labels take taps: not on a locked video
  /// (issue #4675).
  final bool identificationsEditable;

  /// Whether a video's fish labels are hidden: while picking a white point.
  final bool hideIdentifications;

  /// How far up from the bottom the viewer's panel and its scrub bar reach
  /// outside fullscreen, which a video's fish labels keep above (issue
  /// #4762), and an unlocked photo's (issue #4825); 0 while the panel is
  /// hidden.
  final double videoControlsInset;

  /// The species the viewer follows (issue #5084), for the fullscreen bar.
  final String? focusSpeciesId;

  /// Dimmed: the item's Unlink is held until Save (issue #5126).
  final bool dimmed;

  const _PhotoGallery({
    required this.mediaList,
    required this.pageController,
    required this.onPageChanged,
    required this.showOverlay,
    required this.fullscreen,
    required this.onFullscreenTap,
    required this.onSetOverlay,
    required this.onVideoHoldChanged,
    required this.onVideoControllerChanged,
    required this.audio,
    required this.currentIndex,
    required this.people,
    this.pagingLocked = false,
    this.identificationsEditable = true,
    this.hideIdentifications = false,
    this.videoControlsInset = 0,
    this.focusSpeciesId,
    this.dimmed = false,
  });

  @override
  ConsumerState<_PhotoGallery> createState() => _PhotoGalleryState();
}

class _PhotoGalleryState extends ConsumerState<_PhotoGallery> {
  /// Each photo page's zoom, by page index (issue #4825): the labels on a
  /// photo read it to keep their size on screen. By page, as PhotoView keeps
  /// its state by page: when the list shifts, a page keeps the controller
  /// its state listens to. Made when a page is first built, and let go once
  /// that page is gone.
  final _zooms = <int, PhotoViewController>{};

  /// How many mounted photo pages show each page index.
  final _showing = <int, int>{};

  PhotoViewController _zoomOf(int page) =>
      _zooms.putIfAbsent(page, PhotoViewController.new);

  void _shown(int page) => _showing[page] = (_showing[page] ?? 0) + 1;

  void _gone(int page) {
    final left = (_showing[page] ?? 1) - 1;
    if (left > 0) {
      _showing[page] = left;
      return;
    }
    _showing.remove(page);
    // After the frame: a page built again in this frame has been handed
    // the same controller, and keeps it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_showing.containsKey(page)) return;
      _zooms.remove(page)?.dispose();
    });
  }

  @override
  void dispose() {
    for (final zoom in _zooms.values) {
      zoom.dispose();
    }
    _zooms.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaList = widget.mediaList;
    final people = widget.people;
    // A browser's player sends no request headers, so no API key: there an
    // Immich video opens in Immich instead.
    final immichSignedIn = ref.watch(deviceCapabilitiesProvider).isBrowser
        ? null
        : ref.watch(immichSignedInIdsProvider).value;
    final gallery = PhotoViewGallery.builder(
      // Tag mode holds the page still, so dragging a box never swipes.
      scrollPhysics: people.active || widget.pagingLocked
          ? const NeverScrollableScrollPhysics()
          : const BouncingScrollPhysics(),
      pageController: widget.pageController,
      // Build the page either side of the current one, so the next photo has
      // resolved and decoded before a swipe or arrow press brings it in.
      // Built on demand, it slid in empty and popped in afterwards (#3298).
      // Each page's decode is bounded by MediaItemView, so the extra
      // neighbour costs one viewport-sized bitmap, not an original.
      allowImplicitScrolling: true,
      itemCount: mediaList.length,
      onPageChanged: widget.onPageChanged,
      backgroundDecoration: const BoxDecoration(color: Colors.black),
      builder: (context, index) {
        final item = mediaList[index];

        // Videos use custom player, photos use PhotoView
        if (item.isVideo) {
          // Lightroom-linked videos are poster-only (the original is never
          // downloaded), so show the poster with an Open-in-Lightroom play
          // affordance instead of the local player, which would otherwise
          // fail with "video file not found". An Immich video streams its
          // original on a device with the account's key, outside a browser.
          final immichPlays =
              immichSignedIn?.contains(item.connectorAccountId) ?? false;
          if (item.sourceType == MediaSourceType.serviceConnector &&
              !immichPlays) {
            return PhotoViewGalleryPageOptions.customChild(
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.contained,
              child: _ConnectorVideoItem(
                // A page that comes to show another video starts afresh.
                key: ValueKey(item.id),
                item: item,
                sitting: people.sitting,
                fullscreen: widget.fullscreen,
                showControls: widget.showOverlay,
                onFullscreenTap: widget.onFullscreenTap,
              ),
            );
          }
          return PhotoViewGalleryPageOptions.customChild(
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.contained, // No zoom for videos
            child: _VideoItem(
              // Pages are built by index: when the list shifts under one (a
              // saved Unlink, a delete elsewhere), the video now there gets a
              // player of its own rather than the last one's (issue #5126).
              key: ValueKey(item.id),
              item: item,
              isCurrent: index == widget.currentIndex,
              showOverlay: widget.showOverlay,
              fullscreen: widget.fullscreen,
              onSetOverlay: widget.onSetOverlay,
              onHoldChanged: widget.onVideoHoldChanged,
              onControllerChanged: widget.onVideoControllerChanged,
              audio: widget.audio,
              people: people,
              identificationsEditable: widget.identificationsEditable,
              hideIdentifications: widget.hideIdentifications,
              controlsInset: widget.videoControlsInset,
              focusSpeciesId: widget.focusSpeciesId,
            ),
          );
        }

        return PhotoViewGalleryPageOptions.customChild(
          minScale: PhotoViewComputedScale.contained,
          maxScale: PhotoViewComputedScale.covered * 3.0,
          // Tag mode owns the gestures; a zoom already set stays, and the
          // editor inside the child maps taps through it.
          disableGestures: people.active,
          controller: _zoomOf(index),
          child: _PhotoItem(
            item: item,
            page: index,
            showBoxes: widget.showOverlay,
            people: people,
            zoom: _zoomOf(index),
            isCurrent: index == widget.currentIndex,
            identificationsEditable: widget.identificationsEditable,
            hideIdentifications: widget.hideIdentifications,
            // While unlocked the controls stay up: pills keep above them.
            controlsInset: widget.identificationsEditable
                ? widget.videoControlsInset
                : 0,
            onShown: _shown,
            onGone: _gone,
          ),
        );
      },
      loadingBuilder: (context, event) =>
          const Center(child: CircularProgressIndicator(color: Colors.white54)),
    );
    // Always wrapped, so dimming never changes the tree above the pager and
    // costs it its pages; at full opacity it paints straight through.
    return Opacity(opacity: widget.dimmed ? 0.45 : 1, child: gallery);
  }
}

/// Individual photo item that loads full-resolution image.
/// [item], from the list the viewer opened with, drawn with the live row's
/// colour adjustment and profile match (issue #3520): one saved since (the
/// panel, Apply to this dive) shows on every page, not only the current
/// one. MediaItemView does not resolve the image again for those, so a
/// caption or time pin arriving while the page is open does not reload the
/// photo. Also the live row's link to its file, which only a relink changes
/// (Locate, saved in the photo's sitting, issue #4527): the photo is then
/// drawn from the file it now points at, not the one the list was read with.
MediaItem _withLiveRow(WidgetRef ref, MediaItem item) {
  final live = ref.watch(mediaByIdProvider(item.id)).value;
  if (live == null) return item;
  return item.copyWith(
    colorAdjustment: live.colorAdjustment,
    enrichment: live.enrichment ?? item.enrichment,
    sourceType: live.sourceType,
    localPath: live.localPath,
    bookmarkRef: live.bookmarkRef,
    platformAssetId: live.platformAssetId,
  );
}

class _PhotoItem extends ConsumerStatefulWidget {
  final MediaItem item;

  /// Whether the face boxes show: they follow the viewer's controls.
  final bool showBoxes;
  final PeopleTagSession people;

  /// The page's zoom, which the labels on the photo follow (issue #4825).
  final PhotoViewController zoom;

  /// Whether this is the page on screen: only it draws labels.
  final bool isCurrent;

  /// Whether the labels take taps: not on a locked photo.
  final bool identificationsEditable;

  /// Whether the labels are hidden: while picking a white point.
  final bool hideIdentifications;

  /// How far up from the bottom the viewer's controls reach.
  final double controlsInset;

  /// The page this is: the gallery keeps the page's zoom while it shows.
  final int page;

  /// The page is shown, and no longer is.
  final ValueChanged<int> onShown;
  final ValueChanged<int> onGone;

  const _PhotoItem({
    required this.item,
    required this.page,
    required this.showBoxes,
    required this.people,
    required this.zoom,
    required this.isCurrent,
    required this.identificationsEditable,
    required this.hideIdentifications,
    required this.controlsInset,
    required this.onShown,
    required this.onGone,
  });

  @override
  ConsumerState<_PhotoItem> createState() => _PhotoItemState();
}

class _PhotoItemState extends ConsumerState<_PhotoItem> {
  /// How far the photo is zoomed in and moved.
  final _zoom = ValueNotifier<PhotoZoom>((scale: 1, position: Offset.zero));
  StreamSubscription<PhotoViewControllerValue>? _zoomChanges;

  @override
  void initState() {
    super.initState();
    widget.onShown(widget.page);
    _follow(widget.zoom);
  }

  @override
  void didUpdateWidget(_PhotoItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      widget.onShown(widget.page);
      oldWidget.onGone(oldWidget.page);
    }
    if (oldWidget.zoom != widget.zoom) _follow(widget.zoom);
  }

  void _follow(PhotoViewController zoom) {
    unawaited(_zoomChanges?.cancel());
    _zoom.value = (scale: zoom.scale ?? 1, position: zoom.position);
    _zoomChanges = zoom.outputStateStream.listen(
      (value) =>
          _zoom.value = (scale: value.scale ?? 1, position: value.position),
    );
  }

  @override
  void dispose() {
    unawaited(_zoomChanges?.cancel());
    _zoom.dispose();
    widget.onGone(widget.page);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final people = widget.people;
    final imageSize = people.imageSizeOf(item);
    // The sitting's photo is drawn as the sitting has it (issue #4527).
    final drawn = sittingIsOver(people.sitting, item.id)
        ? item
        : _withLiveRow(ref, item);
    // Inside the PhotoView child, so the boxes zoom with the photo and a
    // tag-mode tap lands in the photo's own coordinates.
    return Stack(
      fit: StackFit.expand,
      children: [
        MediaItemView(
          item: drawn,
          fit: BoxFit.contain,
          showAccessActions: true,
          onImageSize: (size) => people.onImageSize(item.id, size),
        ),
        // An Immich photo sharpens to its original as the diver zooms in.
        ConnectorOriginalLayer(item: drawn, zoom: _zoom),
        if (people.active && imageSize != null)
          PeopleTagEditor(
            sitting: people.sitting,
            mediaId: item.id,
            imageSize: imageSize,
            selectedTagId: people.selectedTagId,
            pendingBox: people.pendingBoxFor(item.id),
            canPlace: people.canPlace(item),
            onPlace: (box) => people.onPlace(item, box, null),
            onSelect: people.onSelect,
            onMove: people.onMove,
          )
        else if (!people.active)
          FaceBoxLayer(
            sitting: people.sitting,
            mediaId: item.id,
            imageSize: imageSize,
            visible: widget.showBoxes,
            // A tag naming a diver the app found is drawn as that diver's
            // name pill instead (issue #5887).
            hiddenTagIds:
                diverNamesDrawn(
                  ref,
                  layerBuilt:
                      widget.isCurrent &&
                      !widget.hideIdentifications &&
                      imageSize != null,
                )
                ? {
                    for (final n in namedDiverMarksShown(
                      ref,
                      item.id,
                      people.sitting,
                    ))
                      n.chip.tag.id,
                  }
                : const {},
          ),
        // Name pills and dots on the animals (issue #4825). Out of tag mode
        // and white-point picking, which take the taps.
        if (widget.isCurrent && !people.active && !widget.hideIdentifications)
          PhotoIdentificationLayer(
            item: item,
            imageSize: imageSize,
            zoom: _zoom,
            sitting: people.sitting,
            editable: widget.identificationsEditable,
            bottomInset: widget.controlsInset,
          ),
        // Person dots on the divers found (issue #5887), under the same
        // conditions, while diver finding is on.
        if (diverDetectionEnabled &&
            widget.isCurrent &&
            !people.active &&
            !widget.hideIdentifications)
          PhotoDiverLayer(
            item: item,
            imageSize: imageSize,
            zoom: _zoom,
            sitting: people.sitting,
            editable: widget.identificationsEditable,
            bottomInset: widget.controlsInset,
            onTapMark: (mark, _) => people.onNameDiver?.call(
              item,
              FaceBox(
                x: mark.box.x,
                y: mark.box.y,
                width: mark.box.width,
                height: mark.box.height,
              ),
              null,
            ),
          ),
      ],
    );
  }
}

/// A connector video this device cannot play: a Lightroom one (only a
/// poster is stored) or an Immich one without the key here. Shows the
/// poster with a play badge that opens it in Lightroom or Immich.
class _ConnectorVideoItem extends ConsumerWidget {
  final MediaItem item;

  /// In the viewer's fullscreen mode a tap reveals the exit control rather
  /// than opening Lightroom, and the play badge shows only with the revealed
  /// controls ([showControls]); the badge itself still opens Lightroom.
  final bool fullscreen;
  final bool showControls;
  final VoidCallback? onFullscreenTap;

  /// The photo's sitting, whose colour the poster is drawn with when it is
  /// over this item (issue #4527).
  final EditSession<PhotoRecord>? sitting;

  const _ConnectorVideoItem({
    super.key,
    required this.item,
    this.sitting,
    this.fullscreen = false,
    this.showControls = true,
    this.onFullscreenTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final immichAccounts = ref.watch(immichAccountsProvider).value;
    final isImmich = ref
        .watch(immichAccountIdsProvider)
        .contains(item.connectorAccountId);
    final url = isImmich
        ? immichWebUrlOf(immichAccounts, item)
        : lightroomWebUrlOf(ref.watch(lightroomAccountProvider).value, item);
    final openLabel = isImmich
        ? context.l10n.media_immich_openInImmich
        : context.l10n.media_lightroom_openInLightroom;
    // Shared open action: drives both the pointer tap (GestureDetector) and the
    // semantic activation on the labeled play button so screen readers can
    // actually trigger it, not just announce it.
    final onOpen = url == null
        ? null
        : () => unawaited(
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          );
    final badge = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: url != null,
          label: openLabel,
          onTap: onOpen,
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.play_arrow, color: Colors.white, size: 48),
          ),
        ),
        if (url != null) ...[
          const SizedBox(height: 12),
          // Label already voiced by the Semantics button above.
          ExcludeSemantics(
            child: Text(
              openLabel,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
            ),
          ),
        ],
      ],
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: fullscreen ? onFullscreenTap : onOpen,
      child: Stack(
        alignment: Alignment.center,
        children: [
          MediaItemView(
            item: sittingIsOver(sitting, item.id)
                ? item
                : _withLiveRow(ref, item),
            fit: BoxFit.contain,
          ),
          if (!fullscreen)
            badge
          else if (showControls)
            GestureDetector(onTap: onOpen, child: badge),
        ],
      ),
    );
  }
}
