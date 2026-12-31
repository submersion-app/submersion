import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

/// A gallery asset as this device's photo library reports it: LOCAL capture
/// time, this device's own local identifier.
AssetInfo _asset(String id, {int second = 5, int width = 4032}) => AssetInfo(
  id: id,
  type: AssetType.image,
  createDateTime: DateTime(2026, 7, 18, 10, 0, second),
  width: width,
  height: 3024,
);

/// A linked row as it arrives through sync: the other device's asset id and
/// a capture time stored as wall-clock UTC (the digits of the local time).
MediaItem _row(
  String id, {
  String? platformAssetId,
  int second = 5,
  int width = 4032,
}) => MediaItem(
  id: id,
  diveId: 'dive-1',
  platformAssetId: platformAssetId ?? 'iphone-$id',
  mediaType: MediaType.photo,
  takenAt: DateTime.utc(2026, 7, 18, 10, 0, second),
  width: width,
  height: 3024,
  createdAt: DateTime.utc(2026, 7, 18),
  updatedAt: DateTime.utc(2026, 7, 18),
);

/// Resolver double standing in for [AssetResolutionService.resolveAssetId],
/// whose real implementation needs PhotoKit. Unlisted rows are unavailable.
class _FakeResolver {
  _FakeResolver([this.answers = const {}]);

  final Map<String, ResolutionResult> answers;
  final Set<String> throwingFor = {};
  final List<String> calls = [];

  Future<ResolutionResult> call(MediaItem item) async {
    calls.add(item.id);
    if (throwingFor.contains(item.id)) {
      throw StateError('photo library unavailable');
    }
    return answers[item.id] ??
        const ResolutionResult(status: ResolutionStatus.unavailable);
  }
}

/// A photo library holding [titles] by asset id.
class _FakeTitles implements GalleryTitleLookup {
  _FakeTitles(this.titles);

  final Map<String, String> titles;
  final asked = <String>[];

  @override
  Future<String?> titleOf(String assetId) async {
    asked.add(assetId);
    return titles[assetId];
  }
}

ResolutionResult _resolvedTo(String localId) =>
    ResolutionResult(localAssetId: localId, status: ResolutionStatus.resolved);

List<String> _ids(List<AssetInfo> assets) => assets.map((a) => a.id).toList();

void main() {
  group('LinkedGalleryAssets.withoutLinked', () {
    test('drops a candidate whose id is a linked row synced id', () async {
      final dedupe = LinkedGalleryAssets(resolve: _FakeResolver().call);

      final result = await dedupe.withoutLinked(
        candidates: [_asset('a'), _asset('b', second: 30)],
        linked: [_row('m1', platformAssetId: 'a')],
      );

      expect(_ids(result), ['b']);
    });

    test(
      'drops a candidate that a linked row resolves to on this device',
      () async {
        final dedupe = LinkedGalleryAssets(
          resolve: _FakeResolver({'m1': _resolvedTo('mac-1')}).call,
        );

        final result = await dedupe.withoutLinked(
          candidates: [_asset('mac-1'), _asset('mac-2', second: 30)],
          linked: [_row('m1')],
        );

        expect(_ids(result), ['mac-2']);
      },
    );

    test(
      'does not resolve a row whose synced id is already a candidate',
      () async {
        final resolver = _FakeResolver();
        final dedupe = LinkedGalleryAssets(resolve: resolver.call);

        await dedupe.withoutLinked(
          candidates: [_asset('a'), _asset('b', second: 30)],
          linked: [
            _row('m1', platformAssetId: 'a'),
            _row('m2', second: 50),
          ],
        );

        expect(resolver.calls, ['m2']);
      },
    );

    test(
      'skips resolution entirely once every candidate is accounted for',
      () async {
        final resolver = _FakeResolver();
        final dedupe = LinkedGalleryAssets(resolve: resolver.call);

        final result = await dedupe.withoutLinked(
          candidates: [_asset('a')],
          linked: [
            _row('m1', platformAssetId: 'a'),
            _row('m2', second: 50),
          ],
        );

        expect(result, isEmpty);
        expect(resolver.calls, isEmpty);
      },
    );

    test('treats a burst the resolver cannot split as already linked when '
        'at least as many unresolved rows share its second and size', () async {
      // Two frames in the same second with the same dimensions: the
      // resolver refuses to guess which row is which, but both are linked.
      final dedupe = LinkedGalleryAssets(resolve: _FakeResolver().call);

      final result = await dedupe.withoutLinked(
        candidates: [
          _asset('mac-1'),
          _asset('mac-2'),
          _asset('mac-3', second: 30),
        ],
        linked: [_row('m1'), _row('m2')],
      );

      expect(_ids(result), ['mac-3']);
    });

    test('offers every frame of a burst that has more frames than unresolved '
        'rows, since it cannot tell which ones are new', () async {
      final dedupe = LinkedGalleryAssets(resolve: _FakeResolver().call);

      final result = await dedupe.withoutLinked(
        candidates: [_asset('mac-1'), _asset('mac-2')],
        linked: [_row('m1')],
      );

      expect(_ids(result), ['mac-1', 'mac-2']);
    });

    test('does not count a row towards two frames one UTC offset apart, '
        'so neither is hidden on its account', () async {
      // A stored time has two readings (wall-clock digits restated as local,
      // and the raw instant for rows written before that convention). With a
      // candidate at each, the row cannot be attributed to either.
      // On a host running at UTC the readings coincide and this degenerates
      // to a two-frame burst with one row, which is offered either way.
      final row = _row('m1');
      final atRestated = _asset('mac-1');
      final atRawInstant = AssetInfo(
        id: 'mac-2',
        type: AssetType.image,
        createDateTime: row.takenAt.toLocal(),
        width: 4032,
        height: 3024,
      );
      final dedupe = LinkedGalleryAssets(resolve: _FakeResolver().call);

      final result = await dedupe.withoutLinked(
        candidates: [atRestated, atRawInstant],
        linked: [row],
      );

      expect(_ids(result), ['mac-1', 'mac-2']);
    });

    test('ignores a different size in the same second', () async {
      final dedupe = LinkedGalleryAssets(resolve: _FakeResolver().call);

      final result = await dedupe.withoutLinked(
        candidates: [_asset('mac-1', width: 1920)],
        linked: [_row('m1')],
      );

      expect(_ids(result), ['mac-1']);
    });

    test('counts a row resolved to an asset this scan did not return, since '
        'that cached id cannot be verified here', () async {
      // The resolver trusts its cache without re-proving it, so a stale entry
      // (the library reassigned the photo's local id) resolves to an id that
      // is gone. The photo's real asset is a candidate at the row's exact
      // second and size; if the cached id were live it would be a candidate
      // too.
      final dedupe = LinkedGalleryAssets(
        resolve: _FakeResolver({'m1': _resolvedTo('stale')}).call,
      );

      final result = await dedupe.withoutLinked(
        candidates: [_asset('mac-1')],
        linked: [_row('m1')],
      );

      expect(result, isEmpty);
    });

    test(
      'does not count a row the gallery could not be consulted for',
      () async {
        final dedupe = LinkedGalleryAssets(
          resolve: _FakeResolver({
            'm1': const ResolutionResult(status: ResolutionStatus.accessDenied),
          }).call,
        );

        final result = await dedupe.withoutLinked(
          candidates: [_asset('mac-1')],
          linked: [_row('m1')],
        );

        expect(_ids(result), ['mac-1']);
      },
    );

    test('with no resolver, only synced ids count', () async {
      const dedupe = LinkedGalleryAssets();

      final result = await dedupe.withoutLinked(
        candidates: [_asset('a'), _asset('mac-1')],
        linked: [
          _row('m1', platformAssetId: 'a'),
          _row('m2'),
        ],
      );

      // m2 shares mac-1's second and size, but nothing resolved it.
      expect(_ids(result), ['mac-1']);
    });

    test('ignores rows with no gallery asset id', () async {
      final dedupe = LinkedGalleryAssets(resolve: _FakeResolver().call);
      final localFile = MediaItem(
        id: 'm1',
        diveId: 'dive-1',
        mediaType: MediaType.photo,
        takenAt: DateTime.utc(2026, 7, 18, 10, 0, 5),
        width: 4032,
        height: 3024,
        createdAt: DateTime.utc(2026, 7, 18),
        updatedAt: DateTime.utc(2026, 7, 18),
      );

      final result = await dedupe.withoutLinked(
        candidates: [_asset('mac-1')],
        linked: [localFile],
      );

      expect(_ids(result), ['mac-1']);
    });

    test('a row whose resolution throws claims nothing and does not abort '
        'the others', () async {
      final resolver = _FakeResolver({'m2': _resolvedTo('mac-2')})
        ..throwingFor.add('m1');
      final dedupe = LinkedGalleryAssets(resolve: resolver.call);

      final result = await dedupe.withoutLinked(
        candidates: [_asset('mac-1'), _asset('mac-2', second: 30)],
        linked: [_row('m1'), _row('m2', second: 30)],
      );

      // Nothing was learned about m1, so its same-second frame stays offered.
      expect(_ids(result), ['mac-1']);
    });
  });

  // Issue #6293, the other way round: a photo moved to a photo server names
  // no gallery asset, and is often still on the phone.
  group('a row a connector holds', () {
    MediaItem onServer({String? name = 'IMG_1.HEIC'}) => MediaItem(
      id: 'm1',
      diveId: 'dive-1',
      sourceType: MediaSourceType.serviceConnector,
      connectorAccountId: 'immich1',
      remoteAssetId: 'a1',
      originalFilename: name,
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026, 7, 18, 10, 0, 5, 400),
      createdAt: DateTime.utc(2026, 7, 18),
      updatedAt: DateTime.utc(2026, 7, 18),
    );

    AssetInfo named(String id, String? name, {int second = 5}) => AssetInfo(
      id: id,
      type: AssetType.image,
      createDateTime: DateTime(2026, 7, 18, 10, 0, second),
      width: 4032,
      height: 3024,
      filename: name,
    );

    test('keeps out its photo, by name and capture second', () async {
      final resolver = _FakeResolver();
      final result = await LinkedGalleryAssets(resolve: resolver.call)
          .withoutLinked(
            candidates: [
              named('same', 'img_1.heic'),
              named('other name', 'IMG_2.HEIC'),
              named('other time', 'IMG_1.HEIC', second: 30),
            ],
            linked: [onServer()],
          );

      expect(_ids(result), ['other name', 'other time']);
      // It has no place in the library to look for.
      expect(resolver.calls, isEmpty);
    });

    test('keeps out no file the diver picked in a file dialog', () async {
      final result = await const LinkedGalleryAssets().withoutLinked(
        candidates: [
          named('picked', 'IMG_1.HEIC').copyWith(filePath: '/dives/IMG_1.HEIC'),
          named('gallery', 'IMG_1.HEIC'),
        ],
        linked: [onServer()],
      );
      expect(_ids(result), ['picked']);
    });

    test('keeps out nothing when either has no name', () async {
      const dedupe = LinkedGalleryAssets();
      expect(
        _ids(
          await dedupe.withoutLinked(
            candidates: [named('a', 'IMG_1.HEIC')],
            linked: [onServer(name: null)],
          ),
        ),
        ['a'],
      );
      expect(
        _ids(
          await dedupe.withoutLinked(
            candidates: [named('a', null)],
            linked: [onServer()],
          ),
        ),
        ['a'],
      );
    });

    // photo_manager leaves an Apple photo's name out of a query.
    group('when the library gave no name', () {
      test('asks it for the name of a photo of the same second', () async {
        final titles = _FakeTitles({'a': 'IMG_1.HEIC', 'b': 'IMG_2.HEIC'});
        final result = await LinkedGalleryAssets(titles: titles).withoutLinked(
          candidates: [
            named('a', ''),
            named('b', ''),
            named('c', '', second: 30),
          ],
          linked: [onServer()],
        );

        expect(_ids(result), ['b', 'c']);
        // Only where the name can decide.
        expect(titles.asked, ['a', 'b']);
      });

      test('offers a photo whose name it does not give', () async {
        final result = await LinkedGalleryAssets(
          titles: _FakeTitles(const {}),
        ).withoutLinked(candidates: [named('a', '')], linked: [onServer()]);

        expect(_ids(result), ['a']);
      });

      test('does not ask for a row without a name', () async {
        final titles = _FakeTitles({'a': 'IMG_1.HEIC'});
        final result = await LinkedGalleryAssets(titles: titles).withoutLinked(
          candidates: [named('a', '')],
          linked: [onServer(name: null)],
        );

        expect(_ids(result), ['a']);
        expect(titles.asked, isEmpty);
      });
    });

    test('keeps out its photo when the device has changed time zone', () async {
      final result = await const LinkedGalleryAssets().withoutLinked(
        candidates: [
          named(
            'home',
            'IMG_1.HEIC',
          ).copyWith(createDateTime: DateTime(2026, 7, 18, 8, 0, 5)),
          named(
            'later',
            'IMG_1.HEIC',
          ).copyWith(createDateTime: DateTime(2026, 7, 18, 8, 7, 5)),
        ],
        linked: [onServer()],
      );

      expect(_ids(result), ['later']);
    });

    test('keeps out nothing once its account is removed', () async {
      Future<List<String>> offered(Set<String> accounts) async => _ids(
        await LinkedGalleryAssets(
          accountIds: () async => accounts,
        ).withoutLinked(
          candidates: [named('a', 'IMG_1.HEIC')],
          linked: [onServer()],
        ),
      );

      expect(await offered({'immich1'}), isEmpty);
      expect(await offered({'immich2'}), ['a']);
    });

    test('is not counted out of a burst: with fewer gallery rows than frames '
        'the other frame may be new', () async {
      // One frame is in the log twice, from the gallery of another phone
      // (without a name) and from the server; the other is not in it.
      final result = await LinkedGalleryAssets(resolve: _FakeResolver().call)
          .withoutLinked(
            candidates: [named('a', 'IMG_1.HEIC'), named('b', 'IMG_2.HEIC')],
            linked: [_row('m2'), onServer()],
          );

      expect(_ids(result), ['b']);
    });

    test('and a burst whose frames are all linked stays out', () async {
      final result = await LinkedGalleryAssets(resolve: _FakeResolver().call)
          .withoutLinked(
            candidates: [named('a', 'IMG_1.HEIC'), named('b', 'IMG_2.HEIC')],
            linked: [_row('m2'), _row('m3'), onServer()],
          );

      expect(result, isEmpty);
    });

    test('spares the gallery rows a search once all photos are accounted '
        'for', () async {
      final resolver = _FakeResolver();
      final result = await LinkedGalleryAssets(resolve: resolver.call)
          .withoutLinked(
            candidates: [named('a', 'IMG_1.HEIC')],
            linked: [_row('m2', second: 50), onServer()],
          );

      expect(result, isEmpty);
      expect(resolver.calls, isEmpty);
    });
  });

  group('LinkedGalleryAssets.idsOnThisDevice', () {
    test('returns each synced id plus the id it resolves to here', () async {
      final dedupe = LinkedGalleryAssets(
        resolve: _FakeResolver({'m1': _resolvedTo('mac-1')}).call,
      );

      final ids = await dedupe.idsOnThisDevice([
        _row('m1'),
        _row('m2'),
        _row('m3', platformAssetId: 'same'),
      ]);

      expect(ids, {'iphone-m1', 'mac-1', 'iphone-m2', 'same'});
    });

    test('keeps the synced id when resolution throws', () async {
      final resolver = _FakeResolver()..throwingFor.add('m1');
      final dedupe = LinkedGalleryAssets(resolve: resolver.call);

      final ids = await dedupe.idsOnThisDevice([_row('m1')]);

      expect(ids, {'iphone-m1'});
    });

    test('returns only synced ids when no resolver is supplied', () async {
      const dedupe = LinkedGalleryAssets();

      final ids = await dedupe.idsOnThisDevice([_row('m1')]);

      expect(ids, {'iphone-m1'});
    });
  });
}
