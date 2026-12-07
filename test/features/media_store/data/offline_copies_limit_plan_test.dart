import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/offline_copies_limit_plan.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

KeepCandidate _candidate(String hash, int? size, {bool thumb = false}) =>
    KeepCandidate(
      mediaId: 'm-$hash',
      contentHash: hash,
      type: MediaType.video,
      rendition: false,
      storeStamp: DateTime(2025),
      hasThumb: thumb,
      sizeBytes: size,
    );

({String hash, DateTime at}) _at(String hash, int day) =>
    (hash: hash, at: DateTime(2025, 1, day));

/// The storage limit's walk (issue #5443, review).
void main() {
  test('an upgrade that does not fit keeps the copy already kept', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('new', 2), _at('old', 1)],
      wanted: [_candidate('new', 4000), _candidate('old', 40)],
      keptSizes: {'new': 50, 'old': 40},
      needsFetch: (c) => c.contentHash == 'new',
      sizeOf: (_) async => null,
    );

    expect(plan.within, {'new', 'old'});
    expect(plan.keepAsIs, {'new'});
    expect(plan.reached, isFalse);
  });

  test('an upgrade that fits is fetched', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('new', 2)],
      wanted: [_candidate('new', 80)],
      keptSizes: {'new': 50},
      needsFetch: (_) => true,
      sizeOf: (_) async => null,
    );

    expect(plan.within, {'new'});
    expect(plan.keepAsIs, isEmpty);
  });

  test('an upgrade of unknown size keeps the copy already kept', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('new', 2), _at('old', 1)],
      wanted: [_candidate('new', null), _candidate('old', 40)],
      keptSizes: {'new': 50, 'old': 40},
      needsFetch: (c) => c.contentHash == 'new',
      sizeOf: (_) async => null,
    );

    expect(plan.complete, isTrue);
    expect(plan.within, {'new', 'old'});
    expect(plan.keepAsIs, {'new'});
  });

  test('an item that cannot be downloaded takes no room', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('missing', 3), _at('older', 2)],
      wanted: [_candidate('missing', 80), _candidate('older', 50)],
      keptSizes: const {},
      needsFetch: (_) => true,
      sizeOf: (_) async => null,
      takesNoRoom: {'missing'},
    );

    expect(plan.within, {'older'});
    expect(plan.outside, 1);
  });

  test('an unknown size counted as none walks on, as a lower bound', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('unsized', 3), _at('a', 2), _at('b', 1)],
      wanted: [_candidate('unsized', null)],
      keptSizes: {'a': 60, 'b': 60},
      needsFetch: (c) => c.contentHash == 'unsized',
      sizeOf: (_) async => null,
      unknownAsNone: true,
    );

    expect(plan.complete, isTrue);
    expect(plan.within, {'unsized', 'a'});
  });

  test('a kept poster counts with the copy fetched beside it', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('h', 1)],
      wanted: [_candidate('h', 80)],
      keptSizes: {'h': 30},
      keptThumbSizes: {'h': 30},
      keptCopies: const {},
      needsFetch: (_) => true,
      sizeOf: (_) async => null,
    );

    expect(plan.within, isEmpty);
    // 80 alone would fit; with the poster it is larger than the limit.
    expect(plan.tooLarge, 1);
  });

  test('an item larger than the whole limit is skipped, not a stop', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('huge', 3), _at('a', 2), _at('b', 1)],
      wanted: [_candidate('huge', 500), _candidate('a', 60)],
      keptSizes: {'b': 30},
      needsFetch: (c) => c.contentHash != 'b',
      sizeOf: (_) async => null,
    );

    expect(plan.within, {'a', 'b'});
    expect(plan.tooLarge, 1);
    expect(plan.reached, isFalse);
    expect(plan.outside, 1);
  });

  test('a fetched item counts the poster that comes with it', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 85,
      ranked: [_at('a', 2), _at('b', 1)],
      wanted: [
        _candidate('a', 40, thumb: true),
        _candidate('b', 40, thumb: true),
      ],
      keptSizes: const {},
      needsFetch: (_) => true,
      sizeOf: (_) async => null,
      posterAllowance: 5,
    );

    expect(plan.within, {'a'});
    expect(plan.reached, isTrue);
  });

  test('a kept copy that fits alone stops the walk, though its upgrade is '
      'too large', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('x', 3), _at('y', 2), _at('z', 1)],
      wanted: [_candidate('y', 500)],
      keptSizes: {'x': 50, 'y': 60, 'z': 30},
      needsFetch: (c) => c.contentHash == 'y',
      sizeOf: (_) async => null,
    );

    expect(plan.within, {'x'});
    expect(plan.reached, isTrue);
    expect(plan.tooLarge, 0);
  });

  test('only wanted items count as too large', () async {
    final plan = await planOfflineCopiesLimit(
      limit: 100,
      ranked: [_at('elsewhere', 2), _at('a', 1)],
      wanted: [_candidate('a', 40)],
      keptSizes: {'elsewhere': 500},
      needsFetch: (c) => c.contentHash == 'a',
      sizeOf: (_) async => null,
    );

    expect(plan.within, {'a'});
    expect(plan.tooLarge, 0);
  });
}
