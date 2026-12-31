import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/gallery_titles.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

class _Picker extends Fake implements PhotoPickerService {
  _Picker({
    this.permission = PhotoPermissionStatus.authorized,
    this.supportsGalleryBrowsing = true,
    this.fails = false,
  });

  final PhotoPermissionStatus permission;
  final bool fails;

  @override
  final bool supportsGalleryBrowsing;

  // checkPermission and requestPermission are not faked: they would prompt.
  @override
  Future<PhotoPermissionStatus> currentPermission() async =>
      fails ? throw StateError('no plugin') : permission;
}

class _Library implements GalleryTitleLookup {
  _Library(this.titles, {this.fails = false});

  final Map<String, String> titles;
  final bool fails;
  final asked = <String>[];

  @override
  Future<String?> titleOf(String assetId) async {
    asked.add(assetId);
    if (fails) throw StateError('no library');
    return titles[assetId];
  }
}

MediaItem _row({String? assetId = 'a1'}) => MediaItem(
  id: 'm1',
  platformAssetId: assetId,
  mediaType: MediaType.photo,
  takenAt: DateTime.utc(2026, 7, 1, 10, 30),
  createdAt: DateTime.utc(2026, 7, 2),
  updatedAt: DateTime.utc(2026, 7, 2),
);

/// The names of Apple photos, which photo_manager leaves out of a query.
void main() {
  late List<String> resolved;

  GalleryTitles titles(
    _Library library, {
    _Picker? picker,
    String? foundAs,
    bool resolverFails = false,
  }) {
    resolved = [];
    return GalleryTitles(
      picker: picker ?? _Picker(),
      library: library,
      resolve: (item) async {
        resolved.add(item.id);
        if (resolverFails) throw StateError('no library');
        return foundAs == null
            ? const ResolutionResult(status: ResolutionStatus.unavailable)
            : ResolutionResult(
                localAssetId: foundAs,
                status: ResolutionStatus.resolved,
              );
      },
    );
  }

  test('gives the name the library has', () async {
    expect(
      await titles(_Library({'a1': 'IMG_1.HEIC'})).titleOf('a1'),
      'IMG_1.HEIC',
    );
  });

  test('reads it under a limited selection too', () async {
    final t = titles(
      _Library({'a1': 'IMG_1.HEIC'}),
      picker: _Picker(permission: PhotoPermissionStatus.limited),
    );
    expect(await t.titleOf('a1'), 'IMG_1.HEIC');
  });

  // Reading an asset makes the system ask for access: a check in the
  // background must not.
  for (final (title, picker) in [
    (
      'before access was given',
      _Picker(permission: PhotoPermissionStatus.notDetermined),
    ),
    (
      'when access was refused',
      _Picker(permission: PhotoPermissionStatus.denied),
    ),
    ('where there is no library', _Picker(supportsGalleryBrowsing: false)),
    ('when the access cannot be read', _Picker(fails: true)),
  ]) {
    test('leaves the library alone $title', () async {
      final library = _Library({'a1': 'IMG_1.HEIC'});
      final t = titles(library, picker: picker, foundAs: 'here');
      expect(await t.titleOf('a1'), isNull);
      expect(await t.ofRow(_row()), isNull);
      expect(library.asked, isEmpty);
      expect(resolved, isEmpty);
    });
  }

  test('a library that fails gives no name', () async {
    final t = titles(_Library(const {}, fails: true));
    expect(await t.titleOf('a1'), isNull);
  });

  group('of a row', () {
    test('linked on this device needs no search', () async {
      final t = titles(_Library({'a1': 'IMG_1.HEIC'}));
      expect(await t.ofRow(_row()), 'IMG_1.HEIC');
      expect(resolved, isEmpty);
    });

    test('linked on another device is that of the photo found here', () async {
      final t = titles(_Library({'here': 'IMG_1.HEIC'}), foundAs: 'here');
      expect(await t.ofRow(_row()), 'IMG_1.HEIC');
    });

    test('is not known when the photo is not here', () async {
      final library = _Library(const {});
      expect(await titles(library).ofRow(_row()), isNull);
      expect(library.asked, ['a1']);
    });

    test('is not known when the search fails', () async {
      final t = titles(_Library(const {}), resolverFails: true);
      expect(await t.ofRow(_row()), isNull);
    });

    test('that names no asset is not looked for', () async {
      final library = _Library(const {});
      expect(await titles(library).ofRow(_row(assetId: null)), isNull);
      expect(library.asked, isEmpty);
      expect(resolved, isEmpty);
    });
  });
}
