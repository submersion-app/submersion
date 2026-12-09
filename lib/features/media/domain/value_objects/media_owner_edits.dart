import 'package:equatable/equatable.dart';

import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// The records a photo's sitting attaches it to and takes it off (issue
/// #5272), held until Save like its gear links.
class MediaOwnerEdits extends Equatable {
  const MediaOwnerEdits({this.added = const [], this.removed = const {}});

  static const none = MediaOwnerEdits();

  /// Records attached in the sitting, in the order they were added.
  final List<MediaOwnerRef> added;

  /// Stored records the sitting takes the photo off.
  final Set<MediaOwnerRef> removed;

  bool get isEmpty => added.isEmpty && removed.isEmpty;

  /// With [owner] attached; undoes a removal of it held in the sitting.
  MediaOwnerEdits adding(MediaOwnerRef owner) => removed.contains(owner)
      ? MediaOwnerEdits(added: added, removed: {...removed}..remove(owner))
      : added.contains(owner)
      ? this
      : MediaOwnerEdits(added: [...added, owner], removed: removed);

  /// With [owner] taken off; forgets an attach of it held in the sitting.
  MediaOwnerEdits removing(MediaOwnerRef owner) => added.contains(owner)
      ? MediaOwnerEdits(
          added: [
            for (final a in added)
              if (a != owner) a,
          ],
          removed: removed,
        )
      : MediaOwnerEdits(added: added, removed: {...removed, owner});

  /// [stored] less the removed owners, then the added ones.
  MediaOwners applyTo(MediaOwners stored) {
    var owners = stored;
    for (final r in removed) {
      owners = owners.removing(r);
    }
    for (final a in added) {
      owners = owners.adding(a);
    }
    return owners;
  }

  /// These edits less the ones [stored] has made moot: an attach it has,
  /// a removal it no longer has.
  MediaOwnerEdits prunedTo(MediaOwners stored) => MediaOwnerEdits(
    added: [
      for (final a in added)
        if (!stored.has(a)) a,
    ],
    removed: {
      for (final r in removed)
        if (stored.has(r)) r,
    },
  );

  @override
  List<Object?> get props => [added, removed];
}
