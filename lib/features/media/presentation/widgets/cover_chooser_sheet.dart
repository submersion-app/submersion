import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The widest a chooser tile grows before another column is added.
const double _tileExtent = 120;

/// Picks the photo to stand for a site, a dive or a trip (issue #2023) from
/// the photos that may, returning its id, or null when dismissed.
Future<String?> showCoverChooserSheet(
  BuildContext context, {
  required CoverOwner owner,
  required String ownerId,
  String? currentId,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) =>
      CoverChooserSheet(owner: owner, ownerId: ownerId, currentId: currentId),
);

/// The photos that may stand for a record, newest first, as a grid; the
/// current cover is framed.
class CoverChooserSheet extends ConsumerWidget {
  const CoverChooserSheet({
    super.key,
    required this.owner,
    required this.ownerId,
    this.currentId,
  });

  final CoverOwner owner;
  final String ownerId;
  final String? currentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final photos = ref.watch(
      coverCandidatesProvider((owner: owner, ownerId: ownerId)),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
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
                l10n.media_cover_chooserTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: Spacing.s12),
              Flexible(
                child: photos.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  // A failed read is not an empty record: "add photos"
                  // would send the diver to import duplicates.
                  error: (_, _) => Text(
                    l10n.media_diveMediaSection_errorLoading,
                    style: theme.textTheme.bodyMedium,
                  ),
                  data: (items) => items.isEmpty
                      ? Text(
                          l10n.media_cover_chooserEmpty,
                          style: theme.textTheme.bodyMedium,
                        )
                      : GridView.builder(
                          shrinkWrap: true,
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: _tileExtent,
                                mainAxisSpacing: Spacing.s4,
                                crossAxisSpacing: Spacing.s4,
                              ),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final current = item.id == currentId;
                            return InkWell(
                              key: ValueKey('cover-choice-${item.id}'),
                              onTap: () => Navigator.of(context).pop(item.id),
                              child: DecoratedBox(
                                position: DecorationPosition.foreground,
                                decoration: BoxDecoration(
                                  border: current
                                      ? Border.all(
                                          color: theme.colorScheme.primary,
                                          width: Spacing.s4,
                                        )
                                      : null,
                                ),
                                child: MediaItemView(
                                  item: item,
                                  thumbnail: true,
                                  targetSize: const Size(
                                    _tileExtent,
                                    _tileExtent,
                                  ),
                                ),
                              ),
                            );
                          },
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
