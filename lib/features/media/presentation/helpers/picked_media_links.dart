import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';

/// The Android options a media pick is made with. Any SAF options make
/// android_file_picker report each pick's `content://` URI beside its cache
/// copy; the default transient grant asks for nothing that lasts.
const AndroidOptions pickedMediaAndroidOptions = FilePickerAndroidOptions();

/// The `content://` URI an Android pick came from, or null (another
/// platform, or a pick made without [pickedMediaAndroidOptions]).
Uri? pickedContentUri(PlatformFile file) =>
    file is AndroidPlatformFile ? file.safHandle?.uri : null;

/// The [PickedMediaGalleryLink] over the device's photo library.
final pickedMediaGalleryLinkProvider = Provider<PickedMediaGalleryLink>(
  (ref) => const PickedMediaGalleryLink(PhotoManagerTitleLookup()),
);

/// Picked files as the Files tab stages them (issue #5400).
class PickedGalleryLinks {
  const PickedGalleryLinks({
    required this.paths,
    required this.assetIds,
    required this.alreadyLinked,
  });

  /// The local path of each pick to stage, in pick order.
  final List<String> paths;

  /// The photo library asset each of [paths] came from, where known: those
  /// picks are linked to the library, not to their cache copy.
  final Map<String, String> assetIds;

  /// How many picks were dropped because the dive already links their
  /// asset.
  final int alreadyLinked;
}

/// Sorts [picks] for staging: the path of each, and the library asset it
/// came from where [link] finds one. A pick whose asset is in
/// [alreadyLinkedIds] is left out, as the Gallery tab leaves it out. A pick
/// with no local path is skipped, as it always was.
///
/// The picks are looked up together. [alreadyLinkedIds] is asked only when
/// one of them is in the library: answering it resolves every gallery row
/// the dive links, which no other pick needs.
Future<PickedGalleryLinks> linkPicksToGallery(
  List<PlatformFile> picks, {
  required PickedMediaGalleryLink link,
  Future<Set<String>> Function()? alreadyLinkedIds,
}) async {
  final withPaths = [
    for (final pick in picks)
      if (pick.path case final path?) (pick: pick, path: path),
  ];
  final found = await Future.wait([
    for (final p in withPaths)
      link.assetIdFor(pickedContentUri(p.pick), name: p.pick.name),
  ]);
  final linked = found.any((id) => id != null) && alreadyLinkedIds != null
      ? await alreadyLinkedIds()
      : const <String>{};
  final paths = <String>[];
  final assetIds = <String, String>{};
  var alreadyLinked = 0;
  for (var i = 0; i < withPaths.length; i++) {
    final path = withPaths[i].path;
    final assetId = found[i];
    if (assetId != null && linked.contains(assetId)) {
      alreadyLinked++;
      continue;
    }
    paths.add(path);
    if (assetId != null) assetIds[path] = assetId;
  }
  return PickedGalleryLinks(
    paths: paths,
    assetIds: assetIds,
    alreadyLinked: alreadyLinked,
  );
}
