import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/card_photo/card_photo.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';

class _CountingCovers extends CoverPhotoRepository {
  _CountingCovers(this.covers);

  final Map<CoverOwner, Map<String, String>> covers;
  final calls = <CoverOwner>[];
  final changes = StreamController<void>.broadcast();

  @override
  Stream<void> watchChanges() => changes.stream;

  @override
  Future<Map<String, String>> validCovers(CoverOwner owner) async {
    calls.add(owner);
    return covers[owner] ?? const {};
  }

  @override
  Future<MediaItem?> coverFor(
    CoverOwner owner,
    String ownerId,
    String? mediaId,
  ) async => mediaId == covers[owner]?[ownerId] && mediaId != null
      ? MediaItem(
          id: mediaId,
          filePath: '/p/$mediaId.jpg',
          mediaType: MediaType.photo,
          takenAt: DateTime.utc(2027, 3, 7),
          createdAt: DateTime.utc(2027, 3, 7),
          updatedAt: DateTime.utc(2027, 3, 7),
        )
      : null;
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
      overrides: [coverPhotoRepositoryProvider.overrideWithValue(repository)],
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
