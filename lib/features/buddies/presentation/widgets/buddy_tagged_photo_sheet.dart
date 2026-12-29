import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The widest a tile grows before another column is added, as in the cover
/// chooser.
const double _tileExtent = 120;

/// The part of the window's height the sheet may take.
const double _maxHeightFraction = 0.7;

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
  bool _unavailable = false;

  Future<void> _pick(MediaItem item) async {
    if (_readingId == item.id) return;
    setState(() {
      _readingId = item.id;
      _unavailable = false;
    });
    final photo = await ref.read(buddyTaggedPhotoReaderProvider)(
      widget.buddyId,
      item,
    );
    // Another was tapped meanwhile, or the sheet is closed or closing: a pop
    // would then take the page under it.
    if (!mounted ||
        _readingId != item.id ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    if (photo != null) {
      Navigator.of(context).pop(photo);
      return;
    }
    setState(() {
      _readingId = null;
      _unavailable = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final photos =
        ref.watch(buddyTaggedPhotosProvider(widget.buddyId)).value ??
        const <MediaItem>[];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * _maxHeightFraction,
        ),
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
              Text(
                l10n.buddies_taggedPhotos_title(widget.name),
                style: theme.textTheme.titleMedium,
              ),
              if (_unavailable) ...[
                const SizedBox(height: Spacing.s8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    l10n.buddies_taggedPhotos_unavailable,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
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
