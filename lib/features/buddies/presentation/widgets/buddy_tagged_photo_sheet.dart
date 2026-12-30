import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/helpers/share_color_matrix.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('BuddyTaggedPhotoSheet');

/// The widest a tile grows before another column is added, as in the cover
/// chooser.
const double _tileExtent = 120;

/// The part of the window's height the sheet may take.
const double _maxHeightFraction = 0.7;

/// The part of the sheet the title and message may take before they scroll:
/// at the largest text sizes they are taller than a small phone's sheet, and
/// the grid under them has to stay in reach.
const double _maxHeadingFraction = 0.5;

/// How much of the photo under the progress indicator is hidden.
const double _loadingScrimAlpha = 0.54;

/// Picks a photo [buddyId] is tagged in, to make their profile photo from
/// (issue #6282): read in full, with the part they are tagged on. Null when
/// dismissed. [name] is the buddy, for the title.
Future<TaggedPhoto?> showBuddyTaggedPhotoSheet(
  BuildContext context, {
  required String buddyId,
  required String name,
}) => showModalBottomSheet<TaggedPhoto>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => BuddyTaggedPhotoSheet(buddyId: buddyId, name: name),
);

/// The photos a buddy is tagged in, newest first, as a grid. A tapped one is
/// read before the sheet closes, so one that is not on this device can say
/// so here and another be picked.
class BuddyTaggedPhotoSheet extends ConsumerStatefulWidget {
  const BuddyTaggedPhotoSheet({
    super.key,
    required this.buddyId,
    required this.name,
  });

  final String buddyId;
  final String name;

  @override
  ConsumerState<BuddyTaggedPhotoSheet> createState() =>
      _BuddyTaggedPhotoSheetState();
}

class _BuddyTaggedPhotoSheetState extends ConsumerState<BuddyTaggedPhotoSheet> {
  /// The photo being read: the last one tapped.
  String? _readingId;

  /// The read of it that counts: a photo tapped again after another has an
  /// earlier one on its way too. Null while nothing is read.
  Object? _read;

  /// The last photo read, when it could not be had: what the message is
  /// about. [stillLoading] when that is only for now, and the message reads
  /// it again.
  ({MediaItem item, bool stillLoading})? _missed;

  /// On the message, to bring it into view.
  final _messageKey = GlobalKey();

  Future<void> _pick(MediaItem item) async {
    if (_readingId == item.id) return;
    final request = Object();
    setState(() {
      _readingId = item.id;
      _read = request;
      _missed = null;
    });
    final read = await ref.read(buddyTaggedPhotoReaderProvider)(
      widget.buddyId,
      item,
    );
    var photo = read.photo;
    if (photo != null && _awaits(request)) photo = await _asShown(item, photo);
    if (!mounted || !_awaits(request)) return;
    // A pop takes the route on top, so under a dialog the photo is let go,
    // to be tapped again.
    if (photo != null && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(photo);
      return;
    }
    setState(() {
      _readingId = null;
      _read = null;
      _missed = photo == null
          ? (item: item, stillLoading: read.stillLoading)
          : null;
    });
    if (photo == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final message = _messageKey.currentContext;
        if (message != null) Scrollable.ensureVisible(message);
      });
    }
  }

  /// Whether [request] is still what the sheet waits for: nothing was tapped
  /// after it, and the sheet is neither closed nor closing.
  bool _awaits(Object request) =>
      mounted &&
      _read == request &&
      (ModalRoute.of(context)?.isActive ?? false);

  /// [photo] with the colour correction its tile is drawn with (issue
  /// #3520), or as it is when it has none or the copy cannot be made.
  Future<TaggedPhoto> _asShown(MediaItem item, TaggedPhoto photo) async {
    try {
      final corrected = await correctedShareCopy(ref, item, photo.bytes);
      if (corrected == null) return photo;
      return (bytes: corrected.bytes, startFrame: photo.startFrame);
    } on Object catch (e, st) {
      // Closing the sheet part way lands here too: its ref is gone.
      _log.warning(
        'Colours of tagged photo ${item.id} not corrected',
        error: e,
        stackTrace: st,
      );
      return photo;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final photos =
        ref.watch(buddyTaggedPhotosProvider(widget.buddyId)).value ??
        const <MediaItem>[];
    final maxHeight = MediaQuery.sizeOf(context).height * _maxHeightFraction;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            0,
            Spacing.s16,
            Spacing.s16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: maxHeight * _maxHeadingFraction,
                ),
                child: SingleChildScrollView(
                  // The sheet's own scrolling is the grid's: with two on it, a
                  // tablet's Page Up and Page Down move neither.
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.buddies_taggedPhotos_title(widget.name),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (_missed case final missed?) ...[
                        const SizedBox(height: Spacing.s8),
                        MergeSemantics(
                          key: _messageKey,
                          child: Semantics(
                            liveRegion: true,
                            child: missed.stillLoading
                                ? TextButton.icon(
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                    ),
                                    icon: const Icon(Icons.refresh),
                                    label: Text(
                                      l10n.media_unavailablePlaceholder_stillFetching,
                                    ),
                                    onPressed: () => _pick(missed.item),
                                  )
                                : Text(
                                    l10n.buddies_taggedPhotos_unavailable,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Spacing.s12),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: _tileExtent,
                    mainAxisSpacing: Spacing.s4,
                    crossAxisSpacing: Spacing.s4,
                  ),
                  itemCount: photos.length,
                  itemBuilder: (context, index) {
                    final item = photos[index];
                    return _TaggedPhotoTile(
                      key: ValueKey('tagged-photo-${item.id}'),
                      item: item,
                      reading: item.id == _readingId,
                      onTap: () => _pick(item),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One photo in the grid, with a progress indicator over it while it is read.
class _TaggedPhotoTile extends StatelessWidget {
  const _TaggedPhotoTile({
    super.key,
    required this.item,
    required this.reading,
    required this.onTap,
  });

  final MediaItem item;
  final bool reading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.media_info_typePhoto,
      child: InkWell(
        onTap: onTap,
        child: ExcludeSemantics(
          child: Stack(
            fit: StackFit.expand,
            children: [
              MediaItemView(
                item: item,
                thumbnail: true,
                targetSize: const Size(_tileExtent, _tileExtent),
                // Choosing a photo changes nothing about it, so a missing one
                // is not written to its row, which syncs.
                recordsMissing: false,
                // Its placeholder for a slow photo would take the tap.
                waitsForSlowFetch: true,
              ),
              if (reading)
                ColoredBox(
                  color: scheme.scrim.withValues(alpha: _loadingScrimAlpha),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: foregroundOn(scheme, scheme.scrim),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
