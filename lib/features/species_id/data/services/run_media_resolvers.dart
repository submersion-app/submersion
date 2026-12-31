import 'dart:io';

import 'package:submersion/features/media/domain/entities/media_item.dart';

/// Photo library lookups run at once. Each may search the library, so a
/// whole logbook asked together would flood it (issue #5127).
const int kLibraryLookupsAtOnce = 8;

/// How many of [items] have no original on this device, so a Find species
/// run would have to download them (issue #4727): a file it names that is
/// missing, or a photo library item whose original the library holds only
/// in iCloud ([libraryOriginalHere] says no). Media in [checked] (looked at
/// already with the installed model) is left out: the run does not open it
/// again. [cachedHere] counts a copy already cached here as on the device.
Future<int> notOnDeviceCount(
  List<MediaItem> items, {
  required Future<bool> Function(MediaItem item) libraryOriginalHere,
  Future<bool> Function(MediaItem item)? cachedHere,
  bool Function(String path)? fileExists,
  Set<String> checked = const {},
}) async => (await notOnDeviceIds(
  [
    for (final item in items)
      if (!checked.contains(item.id)) item,
  ],
  libraryOriginalHere: libraryOriginalHere,
  cachedHere: cachedHere,
  fileExists: fileExists,
)).length;

/// The ids of [items] whose original is not on this device, by the rule
/// [notOnDeviceCount] counts with, so one pass can count both what a run
/// opens and what looking at everything again would (issue #5127).
Future<Set<String>> notOnDeviceIds(
  List<MediaItem> items, {
  required Future<bool> Function(MediaItem item) libraryOriginalHere,
  Future<bool> Function(MediaItem item)? cachedHere,
  bool Function(String path)? fileExists,
}) async {
  final exists = fileExists ?? _fileExists;
  final library = [
    for (final item in items)
      if (item.platformAssetId != null) item,
  ];
  final libraryHere = await askInTurns(library, libraryOriginalHere);
  final noFile = [
    for (final item in items)
      if (item.platformAssetId == null && !_fileHere(item, exists)) item,
  ];
  final cached = cachedHere == null
      ? List<bool>.filled(noFile.length, false)
      : await askInTurns(noFile, (item) => _orNot(cachedHere, item));
  return {
    for (final (index, item) in noFile.indexed)
      if (!cached[index]) item.id,
    for (final (index, item) in library.indexed)
      if (!libraryHere[index]) item.id,
  };
}

/// Whether [item]'s original is on this device, by the rule
/// [notOnDeviceCount] counts with: a photo library item whose original the
/// library holds here, a file that exists, or a copy already cached here
/// ([cachedHere]: a cloud-stored original, a network video played before).
/// Any other item with no file of its own (a manifest or URL entry) is
/// fetched to be read, so it is not here.
Future<bool> isOnDevice(
  MediaItem item, {
  required Future<bool> Function(MediaItem item) libraryOriginalHere,
  Future<bool> Function(MediaItem item)? cachedHere,
  bool Function(String path)? fileExists,
}) async {
  if (item.platformAssetId != null) return libraryOriginalHere(item);
  if (_fileHere(item, fileExists ?? _fileExists)) return true;
  return cachedHere != null && await _orNot(cachedHere, item);
}

/// Whether reading [item] from the media store uses its rendition: it has
/// one and no original was uploaded. The store's resolver tries an
/// uploaded original first (and downloads it when it is not cached), so a
/// cached rendition saves a download only for such an item (issue #5127).
bool readsStoreRendition(MediaItem item) =>
    item.remoteUploadedAt == null && item.remoteCompressedUploadedAt != null;

/// [cachedHere] for [item], counting a cache that cannot be asked as
/// holding nothing: the item is then fetched, as before.
Future<bool> _orNot(
  Future<bool> Function(MediaItem item) cachedHere,
  MediaItem item,
) async {
  try {
    return await cachedHere(item);
  } on Object {
    return false;
  }
}

/// What looking for a file came to ([lookForFile]).
enum FileLook {
  opens,

  /// There, but not for this app to open: in a sandbox its bookmark may.
  refused,
  missing,

  /// Nothing in time, as from a network share that is gone.
  noAnswer,
}

/// Looks for the file at [path] by opening it, off the UI isolate and for
/// [wait] at most: a disk or network share that does not answer holds up
/// neither the app nor the photo being analysed meanwhile.
Future<FileLook> lookForFile(
  String path, {
  Future<void> Function(String path) open = _openStart,
  Duration wait = const Duration(seconds: 2),
}) async {
  try {
    return await open(path)
        .then((_) => FileLook.opens)
        .timeout(wait, onTimeout: () => FileLook.noAnswer);
  } on PathNotFoundException {
    return FileLook.missing;
  } on FileSystemException {
    return FileLook.refused;
  }
}

Future<void> _openStart(String path) => File(path).openRead(0, 1).drain<void>();

bool _fileExists(String path) => File(path).existsSync();

bool _fileHere(MediaItem item, bool Function(String path) exists) {
  final path = item.localPath;
  return path != null && path.isNotEmpty && exists(path);
}

/// [ask] over [items], at most [kLibraryLookupsAtOnce] at a time, the
/// answers in the items' order.
Future<List<bool>> askInTurns(
  List<MediaItem> items,
  Future<bool> Function(MediaItem item) ask,
) async {
  final answers = List<bool>.filled(items.length, false);
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final index = next++;
      answers[index] = await ask(items[index]);
    }
  }

  await Future.wait([
    for (var i = 0; i < kLibraryLookupsAtOnce && i < items.length; i++)
      worker(),
  ]);
  return answers;
}
