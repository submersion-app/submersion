import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/card_photo/card_photo.dart';
import 'package:submersion/features/dive_log/presentation/providers/card_photo_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';

class _CountingCovers extends CoverPhotoRepository {
  _CountingCovers(this.covers);

  final Map<CoverOwner, Map<String, String>> covers;
  final calls = <CoverOwner>[];

  /// The profile each read was made for.
  final viewers = <String?>[];
  final changes = StreamController<void>.broadcast();

  /// What [automaticTripCovers] gives, or null to fail the read.
  List<MediaItem>? automatic = const [];

  @override
  Stream<void> watchChanges() => changes.stream;

  @override
  Stream<void> watchTripCoverChanges() => changes.stream;

  @override
  Future<List<MediaItem>> automaticTripCovers(
    String tripId, {
    String? viewerId,
    int limit = 3,
  }) async {
    viewers.add(viewerId);
    return automatic ?? (throw StateError('the read failed'));
  }

  @override
  Future<Map<String, String>> validCovers(
    CoverOwner owner, {
    String? viewerId,
  }) async {
    calls.add(owner);
    viewers.add(viewerId);
    return covers[owner] ?? const {};
  }

  @override
  Future<MediaItem?> coverFor(
    CoverOwner owner,
    String ownerId,
    String? mediaId, {
    String? viewerId,
  }) async {
    viewers.add(viewerId);
    if (mediaId == null || mediaId != covers[owner]?[ownerId]) return null;
    return MediaItem(
      id: mediaId,
      filePath: '/p/$mediaId.jpg',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2027, 3, 7),
      createdAt: DateTime.utc(2027, 3, 7),
      updatedAt: DateTime.utc(2027, 3, 7),
    );
  }
}

/// The cover providers (issue #2023): lists read every cover of a kind in
/// one call, and each card watches only its own entry.
void main() {
  late _CountingCovers repository;
  late ProviderContainer container;

  setUp(() {
    repository = _CountingCovers({
      CoverOwner.dive: {'d1': 'm1', 'd2': 'm2'},
      CoverOwner.site: {'s1': 'm3'},
    });
    container = ProviderContainer(
      overrides: [
        coverPhotoRepositoryProvider.overrideWithValue(repository),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'ann'),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(repository.changes.close);
  });

  test('coverPhotosByOwnerProvider reads all covers in one call', () async {
    final subs = [
      for (final id in ['d1', 'd2', 'd3'])
        container.listen(
          coverCardPhotoProvider((owner: CoverOwner.dive, ownerId: id)),
          (_, _) {},
        ),
    ];
    await container.read(coverPhotosByOwnerProvider(CoverOwner.dive).future);
    expect(repository.calls, [CoverOwner.dive]);
    expect(subs[0].read(), const CardPhoto(mediaId: 'm1', focusBoxes: []));
    expect(subs[1].read()?.mediaId, 'm2');
    expect(subs[2].read(), isNull);
  });

  // A cover the card could not draw (a video with no poster frame here, a
  // missing file) leaves the card to its other photos, map or colour, as
  // a failed dive photo does (issue #5767).
  test('a cover that failed to draw is dropped from its card', () async {
    final sub = container.listen(
      coverCardPhotoProvider((owner: CoverOwner.dive, ownerId: 'd1')),
      (_, _) {},
    );
    await container.read(coverPhotosByOwnerProvider(CoverOwner.dive).future);
    expect(sub.read()?.mediaId, 'm1');

    container.read(failedCardPhotosProvider.notifier).markFailed('m1');

    expect(sub.read(), isNull);
    expect(
      container
          .read(coverCardPhotoProvider((owner: CoverOwner.dive, ownerId: 'd2')))
          ?.mediaId,
      'm2',
    );
  });

  test('coverCardPhotoProvider is null for an owner with no cover', () async {
    await container.read(coverPhotosByOwnerProvider(CoverOwner.trip).future);
    expect(
      container.read(
        coverCardPhotoProvider((owner: CoverOwner.trip, ownerId: 't1')),
      ),
      isNull,
    );
  });

  test('a change re-reads the covers', () async {
    container.listen(coverPhotosByOwnerProvider(CoverOwner.site), (_, _) {});
    await container.read(coverPhotosByOwnerProvider(CoverOwner.site).future);
    repository.changes.add(null);
    await Future<void>.delayed(Duration.zero);
    await container.read(coverPhotosByOwnerProvider(CoverOwner.site).future);
    expect(repository.calls, [CoverOwner.site, CoverOwner.site]);
  });

  // Another profile's photo the trip or site page hides is no cover to
  // this one, so every read names the current profile (issue #2023).
  test('covers are read as the current profile sees them', () async {
    await container.read(coverPhotosByOwnerProvider(CoverOwner.dive).future);
    await container.read(
      coverMediaProvider((
        owner: CoverOwner.site,
        ownerId: 's1',
        mediaId: 'm3',
      )).future,
    );
    expect(repository.viewers, ['ann', 'ann']);
  });

  // The photo a trip shows until a cover is chosen (issue #6062).
  group('the automatic trip cover', () {
    MediaItem photo(String id) => MediaItem(
      id: id,
      filePath: '/p/$id.jpg',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2027, 3, 7),
      createdAt: DateTime.utc(2027, 3, 7),
      updatedAt: DateTime.utc(2027, 3, 7),
    );

    Future<ProviderSubscription<MediaItem?>> pick() async {
      final sub = container.listen(automaticTripCoverProvider('t1'), (_, _) {});
      await container.read(automaticTripCoversProvider('t1').future);
      return sub;
    }

    test('is the best of the trip\'s photos, as the current profile sees '
        'them', () async {
      repository.automatic = [photo('a'), photo('b')];
      final sub = await pick();
      expect(sub.read()?.id, 'a');
      expect(repository.viewers, ['ann']);
    });

    test('moves past photos that could not be drawn, then gives up', () async {
      repository.automatic = [photo('a'), photo('b'), photo('c')];
      final sub = await pick();
      final failed = container.read(
        failedAutomaticCoversProvider((tripId: 't1', viewerId: 'ann')).notifier,
      );
      failed.markFailed('a');
      expect(sub.read()?.id, 'b');
      failed
        ..markFailed('b')
        ..markFailed('c');
      expect(sub.read(), isNull);
    });

    // A photo found missing elsewhere is flagged so in the database, and the
    // list read again leaves it out and brings in the next.
    test('gives up after three failures though the list is read again with '
        'others', () async {
      repository.automatic = [photo('a'), photo('b'), photo('c')];
      final sub = await pick();
      final failed = container.read(
        failedAutomaticCoversProvider((tripId: 't1', viewerId: 'ann')).notifier,
      );
      for (final id in ['a', 'b', 'c']) {
        failed.markFailed(id);
      }
      repository.automatic = [photo('d'), photo('e'), photo('f')];
      repository.changes.add(null);
      await Future<void>.delayed(Duration.zero);
      final read = await container.read(
        automaticTripCoversProvider('t1').future,
      );
      expect(read.first.id, 'd');
      expect(sub.read(), isNull);
    });

    test('one trip\'s failures leave another\'s photos alone', () async {
      repository.automatic = [photo('d')];
      for (final id in ['a', 'b', 'c']) {
        container
            .read(
              failedAutomaticCoversProvider((
                tripId: 't2',
                viewerId: 'ann',
              )).notifier,
            )
            .markFailed(id);
      }
      expect((await pick()).read()?.id, 'd');
    });

    // The header draws the original, a dive card a thumbnail that may be on
    // this device when the original is not.
    test('its failures and the dive cards\' are kept apart', () async {
      repository.automatic = [photo('a'), photo('b')];
      final sub = await pick();
      container.read(failedCardPhotosProvider.notifier).markFailed('a');
      expect(sub.read()?.id, 'a');

      container
          .read(
            failedAutomaticCoversProvider((
              tripId: 't1',
              viewerId: 'ann',
            )).notifier,
          )
          .markFailed('b');
      expect(container.read(failedCardPhotosProvider), {'a'});
    });

    test('follows a change to the trip\'s photos', () async {
      final sub = await pick();
      expect(sub.read(), isNull);
      repository.automatic = [photo('new')];
      repository.changes.add(null);
      await Future<void>.delayed(Duration.zero);
      await container.read(automaticTripCoversProvider('t1').future);
      expect(sub.read()?.id, 'new');
    });

    test('is none when the read fails', () async {
      repository.automatic = null;
      expect((await pick()).read(), isNull);
    });
  });

  test('coverMediaProvider resolves a qualifying id', () async {
    final item = await container.read(
      coverMediaProvider((
        owner: CoverOwner.site,
        ownerId: 's1',
        mediaId: 'm3',
      )).future,
    );
    expect(item?.id, 'm3');
    expect(
      await container.read(
        coverMediaProvider((
          owner: CoverOwner.site,
          ownerId: 's1',
          mediaId: null,
        )).future,
      ),
      isNull,
    );
  });
}
