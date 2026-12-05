import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/media_serving_recorder.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

void main() {
  test('records and reads back a successful resolution', () {
    final r = MediaServingRecorder(now: () => DateTime.utc(2026, 8, 16));

    r.record(
      'm1',
      thumbnail: false,
      servedFrom: ServedFrom.storeCache,
      servedTier: ServedTier.original,
    );

    final obs = r.lastFor('m1', thumbnail: false)!;
    expect(obs.servedFrom, ServedFrom.storeCache);
    expect(obs.servedTier, ServedTier.original);
    expect(obs.failure, isNull);
    expect(obs.storeFallbackUsed, isFalse);
    expect(obs.observedAt, DateTime.utc(2026, 8, 16));
  });

  test('thumbnail and original observations do not overwrite each other', () {
    final r = MediaServingRecorder();

    r.record('m1', thumbnail: true, servedFrom: ServedFrom.storeCache);
    r.record('m1', thumbnail: false, servedFrom: ServedFrom.storeNetwork);

    expect(r.lastFor('m1', thumbnail: true)!.servedFrom, ServedFrom.storeCache);
    expect(
      r.lastFor('m1', thumbnail: false)!.servedFrom,
      ServedFrom.storeNetwork,
    );
  });

  test('records a failure with no source', () {
    final r = MediaServingRecorder();

    r.record(
      'm1',
      thumbnail: false,
      failure: UnavailableKind.notFound,
      storeFallbackUsed: true,
    );

    final obs = r.lastFor('m1', thumbnail: false)!;
    expect(obs.servedFrom, isNull);
    expect(obs.failure, UnavailableKind.notFound);
    expect(obs.storeFallbackUsed, isTrue);
  });

  test('returns null for an item never observed', () {
    expect(MediaServingRecorder().lastFor('nope', thumbnail: false), isNull);
  });

  test('evicts least recently recorded beyond maxEntries', () {
    final r = MediaServingRecorder(maxEntries: 2);

    r.record('a', thumbnail: false, servedFrom: ServedFrom.localDisk);
    r.record('b', thumbnail: false, servedFrom: ServedFrom.localDisk);
    r.record('c', thumbnail: false, servedFrom: ServedFrom.localDisk);

    expect(r.entryCount, 2);
    expect(r.lastFor('a', thumbnail: false), isNull);
    expect(r.lastFor('b', thumbnail: false), isNotNull);
    expect(r.lastFor('c', thumbnail: false), isNotNull);
  });

  test('re-recording an id refreshes its recency', () {
    final r = MediaServingRecorder(maxEntries: 2);

    r.record('a', thumbnail: false, servedFrom: ServedFrom.localDisk);
    r.record('b', thumbnail: false, servedFrom: ServedFrom.localDisk);
    r.record('a', thumbnail: false, servedFrom: ServedFrom.storeCache);
    r.record('c', thumbnail: false, servedFrom: ServedFrom.localDisk);

    expect(r.lastFor('a', thumbnail: false)!.servedFrom, ServedFrom.storeCache);
    expect(r.lastFor('b', thumbnail: false), isNull);
  });

  test('notifies listeners on record', () {
    final r = MediaServingRecorder();
    var notifications = 0;
    r.addListener(() => notifications++);

    r.record('m1', thumbnail: false, servedFrom: ServedFrom.localDisk);

    expect(notifications, 1);
  });

  // Every grid tile's provenance badge listens, and a tile scrolled back
  // into view resolves again to the answer it had (issue #5332). Notifying
  // for that ran every built badge's listener per tile, hundreds of them at
  // the smallest thumbnail size, while the answer changed for none.
  test('does not notify when an item resolves to the answer it had', () {
    var now = DateTime.utc(2026, 12, 4);
    final r = MediaServingRecorder(now: () => now);
    var notifications = 0;
    r.addListener(() => notifications++);

    r.record('m1', thumbnail: true, servedFrom: ServedFrom.platformGallery);
    now = now.add(const Duration(minutes: 1));
    r.record('m1', thumbnail: true, servedFrom: ServedFrom.platformGallery);

    expect(notifications, 1);
    // The observation itself is still the newest one.
    expect(r.lastFor('m1', thumbnail: true)!.observedAt, now);
  });

  test('notifies when an item resolves to a different answer', () {
    final r = MediaServingRecorder();
    var notifications = 0;
    r.addListener(() => notifications++);

    r.record('m1', thumbnail: true, servedFrom: ServedFrom.platformGallery);
    r.record('m1', thumbnail: true, servedFrom: ServedFrom.storeCache);
    r.record(
      'm1',
      thumbnail: true,
      servedFrom: ServedFrom.storeCache,
      storeFallbackUsed: true,
    );
    r.record(
      'm1',
      thumbnail: true,
      failure: UnavailableKind.notFound,
      storeFallbackUsed: true,
    );

    expect(notifications, 4);
  });

  test('holds as many observations as the smallest thumbnails build', () {
    // About 800 tiles are built at the smallest stop on a desktop pane; a
    // badge whose entry was evicted falls back to a guess.
    expect(MediaServingRecorder().maxEntries, greaterThanOrEqualTo(2000));
  });

  // A resolution can outlive the container that owns the recorder: a
  // FutureProvider still in flight when a ProviderContainer is disposed runs
  // its continuation afterwards and records into a notifier that is already
  // gone. notifyListeners asserts in that state, so the write has to be
  // dropped rather than attempted.
  test('recording after dispose is a no-op rather than a throw', () {
    final r = MediaServingRecorder()..dispose();

    expect(
      () => r.record('m1', thumbnail: false, servedFrom: ServedFrom.localDisk),
      returnsNormally,
    );
    expect(r.lastFor('m1', thumbnail: false), isNull);
  });
}
