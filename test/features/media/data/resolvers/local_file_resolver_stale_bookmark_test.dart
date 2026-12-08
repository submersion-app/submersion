import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

/// Bookmark storage that hands out one blob and records every write.
class _RecordingStorage extends LocalBookmarkStorage {
  _RecordingStorage({this.failWrites = false})
    : super(storage: null as dynamic);

  final bool failWrites;
  final Map<String, Uint8List> written = {};

  @override
  Future<Uint8List?> read(String ref) async => Uint8List.fromList([1, 2]);

  @override
  Future<void> write(String ref, Uint8List blob) async {
    if (failWrites) throw StateError('keychain locked');
    written[ref] = blob;
  }
}

/// Reads [bytes] through a bookmark, handing back [refreshed] as the native
/// side does when the stored bookmark resolved stale.
class _Platform implements LocalMediaPlatform {
  _Platform({this.refreshed, this.readFails = false});

  final Uint8List? refreshed;

  /// The bookmark resolves but the file does not read: the native side
  /// still hands back the fresh bookmark, with the failure.
  final bool readFails;

  @override
  Future<BookmarkedBytes> readBookmarkBytes(Uint8List bookmarkBlob) async {
    if (readFails) {
      throw BookmarkReadFailure(
        StateError('read failed'),
        refreshedBookmark: refreshed,
      );
    }
    return BookmarkedBytes(
      Uint8List.fromList([10, 20, 30]),
      refreshedBookmark: refreshed,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} should not be called');
}

MediaItem _linked() => MediaItem(
  id: 'x',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.localFile,
  bookmarkRef: 'ref-1',
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

LocalFileResolver _resolver(LocalBookmarkStorage storage, _Platform platform) =>
    LocalFileResolver(
      bookmarkStorage: storage,
      platform: platform,
      usesSecurityScopedBookmarks: () => true,
    );

/// Issue #5502: a bookmark that resolves stale is replaced by the fresh one
/// the native read minted, so a later move cannot leave it unresolvable.
void main() {
  test('a stale bookmark is replaced by the fresh one', () async {
    final storage = _RecordingStorage();
    final fresh = Uint8List.fromList([7, 7, 7]);
    final data = await _resolver(
      storage,
      _Platform(refreshed: fresh),
    ).resolve(_linked());
    expect((data as BytesData).bytes, [10, 20, 30]);
    expect(storage.written, {'ref-1': fresh});
  });

  test('a bookmark that is not stale is left as it is', () async {
    final storage = _RecordingStorage();
    final data = await _resolver(storage, _Platform()).resolve(_linked());
    expect(data, isA<BytesData>());
    expect(storage.written, isEmpty);
  });

  test('a stale bookmark whose file fails to read is still replaced', () async {
    final storage = _RecordingStorage();
    final fresh = Uint8List.fromList([7, 7, 7]);
    final data = await _resolver(
      storage,
      _Platform(refreshed: fresh, readFails: true),
    ).resolve(_linked());
    expect(data, isA<UnavailableData>());
    expect(storage.written, {'ref-1': fresh});
  });

  test('a refresh that cannot be stored still serves the photo', () async {
    final storage = _RecordingStorage(failWrites: true);
    final data = await _resolver(
      storage,
      _Platform(refreshed: Uint8List.fromList([7])),
    ).resolve(_linked());
    expect((data as BytesData).bytes, [10, 20, 30]);
  });
}
