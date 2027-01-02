import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media/presentation/widgets/video_playback_opener.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A player per created controller. A source whose URI is in [failing]
/// fails to initialise; every other one initialises at once.
class _FakePlatform extends VideoPlayerPlatform {
  final Set<String> failing = {};

  /// Sources that neither start nor fail.
  final Set<String> silent = {};

  /// Sources whose seek the platform refuses.
  final Set<String> failingSeeks = {};
  final Map<int, StreamController<VideoEvent>> _events = {};
  final Map<int, String> sources = {};
  final Map<int, Duration> seeks = {};
  final Set<int> playing = {};
  final Set<int> disposed = {};

  /// Volume and play calls in order, as `(playerId, 'volume' | 'play',
  /// volume)`, so a test can tell what a player's volume was when it began
  /// to play.
  final List<(int, String, double?)> calls = [];
  int _next = 0;

  /// When set, every player waits for it before it is created.
  Completer<void>? createGate;

  Future<int?> _create(DataSource source) async {
    final gate = createGate;
    if (gate != null) await gate.future;
    final id = ++_next;
    final uri = source.uri ?? '';
    sources[id] = uri;
    // Announced once the controller listens: a broadcast stream drops
    // whatever is added before that.
    late final StreamController<VideoEvent> events;
    events = _events[id] = StreamController<VideoEvent>.broadcast(
      onListen: () => scheduleMicrotask(() {
        if (silent.contains(uri)) return;
        if (failing.contains(uri)) {
          events.addError(
            PlatformException(code: 'VideoError', message: 'cannot decode'),
          );
        } else {
          events.add(
            VideoEvent(
              eventType: VideoEventType.initialized,
              duration: const Duration(seconds: 60),
              size: const Size(640, 360),
              rotationCorrection: 0,
            ),
          );
        }
      }),
    );
    return id;
  }

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) => _create(dataSource);
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) =>
      _create(options.dataSource);
  @override
  Future<void> dispose(int playerId) async => disposed.add(playerId);
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> play(int playerId) async {
    calls.add((playerId, 'play', null));
    playing.add(playerId);
  }

  @override
  Future<void> pause(int playerId) async => playing.remove(playerId);
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      calls.add((playerId, 'volume', volume));

  /// The volume [playerId] was last given before its first play, or null
  /// when it never played.
  double? volumeAtFirstPlay(int playerId) {
    double? volume;
    for (final (id, call, value) in calls) {
      if (id != playerId) continue;
      if (call == 'play') return volume;
      volume = value;
    }
    return null;
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    if (failingSeeks.contains(sources[playerId])) {
      throw PlatformException(code: 'SeekError', message: 'refused');
    }
    seeks[playerId] = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      seeks[playerId] ?? Duration.zero;

  /// Every mix-with-others setting a player asked for, oldest first.
  final List<bool> mixWithOthers = [];

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async =>
      this.mixWithOthers.add(mixWithOthers);
  @override
  Widget buildView(int playerId) => const SizedBox.expand();

  int idOf(VideoPlayerController controller) =>
      sources.entries.lastWhere((e) => e.value == controller.dataSource).key;

  /// Fails a player that already started, as an expired link does.
  void failAfterStart(VideoPlayerController controller) =>
      _events[idOf(controller)]!.addError(
        PlatformException(code: 'VideoError', message: 'link expired'),
      );
}

/// A candidate whose every open gives a new numbered URL under [name].
class _Candidate {
  _Candidate(this.name, this.tier);

  final String name;
  final ServedTier tier;
  final List<Uri> opened = [];
  final List<Uri> closed = [];

  StreamCandidate get candidate => StreamCandidate(
    tier: tier,
    open: () async {
      final url = Uri.parse('https://store.test/$name/${opened.length + 1}');
      opened.add(url);
      return url;
    },
    close: closed.add,
  );
}

void main() {
  late _FakePlatform platform;
  late List<Future<void>> releasing;
  late List<VideoPlayerController> created;
  final sentHeaders = <Map<String, String>>[];

  setUp(() {
    final original = VideoPlayerPlatform.instance;
    addTearDown(() => VideoPlayerPlatform.instance = original);
    platform = _FakePlatform();
    VideoPlayerPlatform.instance = platform;
    sentHeaders.clear();
    // Runs before the restore above: a release still running after it
    // would reach the real platform.
    releasing = [];
    created = [];
    // Every player made here, disposed before the restore: a playing one
    // polls its position on a timer that would otherwise reach the real
    // platform after the test (CI runs many files in one isolate).
    addTearDown(() async {
      await Future.wait(releasing);
      await Future.wait(created.map((c) => c.dispose()));
    });
  });

  VideoPlayerController network(Uri url, Map<String, String> headers) {
    sentHeaders.add(headers);
    final controller = VideoPlayerController.networkUrl(url);
    created.add(controller);
    return controller;
  }

  VideoPlayerController file(String path) {
    final controller = VideoPlayerController.file(File(path));
    created.add(controller);
    return controller;
  }

  void release(VideoPlayerController controller) =>
      releasing.add(controller.dispose());

  VideoPlaybackOpener openerFor(List<_Candidate> candidates) =>
      VideoPlaybackOpener(
        StreamPlayback([for (final c in candidates) c.candidate]),
        release: release,
        network: network,
      );

  test(
    'falls back to the rendition when the original fails to initialise',
    () async {
      final original = _Candidate('original', ServedTier.original);
      final rendition = _Candidate('rendition', ServedTier.rendition);
      platform.failing.add('https://store.test/original/1');
      final opener = openerFor([original, rendition]);
      final controller = await opener.open();
      expect(controller.dataSource, 'https://store.test/rendition/1');
      expect(controller.value.isInitialized, isTrue);
      expect(original.closed, original.opened);
      expect(platform.disposed, contains(1));
    },
  );

  test('throws when every candidate fails', () async {
    final original = _Candidate('original', ServedTier.original);
    platform.failing.add('https://store.test/original/1');
    final opener = openerFor([original]);
    await expectLater(opener.open(), throwsA(isA<PlatformException>()));
    expect(original.closed, original.opened);
  });

  test(
    'reopens once after an error at the same position and play state',
    () async {
      final original = _Candidate('original', ServedTier.original);
      final opener = openerFor([original]);
      final first = await opener.open();
      await first.seekTo(const Duration(seconds: 12));
      await first.play();
      final next = await opener.reopenAfterError(first);
      expect(next, isNotNull);
      expect(next!.dataSource, 'https://store.test/original/2');
      final id = platform.idOf(next);
      expect(platform.seeks[id], const Duration(seconds: 12));
      expect(platform.playing, contains(id));
      expect(original.closed, [Uri.parse('https://store.test/original/1')]);
    },
  );

  group('the version playing (issue #6158)', () {
    late _Candidate original;
    late _Candidate rendition;
    setUp(() {
      original = _Candidate('original', ServedTier.original);
      rendition = _Candidate('rendition', ServedTier.rendition);
    });

    test('is the one that opened', () async {
      final opener = openerFor([original, rendition]);
      expect(opener.playing, isNull);
      await opener.open();
      expect(opener.playing!.tier, ServedTier.original);
    });

    test('is the next one when the first does not open', () async {
      platform.failing.add('https://store.test/original/1');
      final opener = openerFor([original, rendition]);
      await opener.open();
      expect(opener.playing!.tier, ServedTier.rendition);
    });

    test(
      'moves on when the reopened one does not open, where it was',
      () async {
        final opener = openerFor([original, rendition]);
        final first = await opener.open();
        await first.seekTo(const Duration(seconds: 42));
        await first.play();
        // The server no longer hands the original out.
        platform.failing.add('https://store.test/original/2');
        final next = await opener.reopenAfterError(first);
        expect(next!.dataSource, 'https://store.test/rendition/1');
        expect(opener.playing!.tier, ServedTier.rendition);
        final id = platform.idOf(next);
        expect(platform.seeks[id], const Duration(seconds: 42));
        expect(platform.playing, contains(id));
      },
    );
  });

  group('let go while it still opens (issue #6158)', () {
    test('a stream releases its player at once, and tries no other '
        'version', () async {
      final original = _Candidate('original', ServedTier.original);
      final rendition = _Candidate('rendition', ServedTier.rendition);
      platform.silent.add('https://store.test/original/1');
      final opener = openerFor([original, rendition]);
      final opening = opener.open().timeout(const Duration(seconds: 5));
      await pumpEventQueue();
      expect(platform.sources, hasLength(1));

      opener.dispose();
      await expectLater(opening, throwsA(isA<StateError>()));
      await Future.wait(releasing);
      expect(platform.disposed, {1});
      expect(original.closed, original.opened);
      expect(rendition.opened, isEmpty);
    });

    test('so does one that is being reopened', () async {
      final original = _Candidate('original', ServedTier.original);
      final rendition = _Candidate('rendition', ServedTier.rendition);
      final opener = openerFor([original, rendition]);
      final first = await opener.open();
      platform.silent.add('https://store.test/original/2');
      final reopening = opener
          .reopenAfterError(first)
          .timeout(const Duration(seconds: 5));
      await pumpEventQueue();

      opener.dispose();
      await expectLater(reopening, throwsA(isA<StateError>()));
      await Future.wait(releasing);
      expect(platform.disposed, {2});
      expect(rendition.opened, isEmpty);
    });
  });

  group('watch', () {
    test(
      'a player that fails is reopened where it was and as it was',
      () async {
        // An error resets a controller's value to position zero, paused:
        // the resume point has to come from before the error.
        final original = _Candidate('original', ServedTier.original);
        final opener = openerFor([original]);
        final first = await opener.open();
        final replaced = Completer<VideoPlayerController?>();
        opener.watch(first, onReplaced: replaced.complete);
        await first.seekTo(const Duration(seconds: 12));
        await first.play();
        platform.failAfterStart(first);
        final next = await replaced.future;
        expect(next!.dataSource, 'https://store.test/original/2');
        final id = platform.idOf(next);
        expect(platform.seeks[id], const Duration(seconds: 12));
        expect(platform.playing, contains(id));
        await Future.wait(releasing);
        expect(platform.disposed, contains(platform.idOf(first)));
        expect(original.closed, [Uri.parse('https://store.test/original/1')]);
      },
    );

    test('a player that failed before it was watched is reopened', () async {
      final original = _Candidate('original', ServedTier.original);
      final opener = openerFor([original]);
      final first = await opener.open();
      platform.failAfterStart(first);
      await pumpEventQueue();
      expect(first.value.hasError, isTrue);
      final replaced = Completer<VideoPlayerController?>();
      opener.watch(first, onReplaced: replaced.complete);
      final next = await replaced.future;
      expect(next!.dataSource, 'https://store.test/original/2');
    });

    test('the reopened player is watched in turn', () async {
      final original = _Candidate('original', ServedTier.original);
      final rendition = _Candidate('rendition', ServedTier.rendition);
      final opener = openerFor([original, rendition]);
      final first = await opener.open();
      // Broadcast, so each step listens only for its own replacement.
      final replacements = StreamController<VideoPlayerController?>.broadcast();
      addTearDown(replacements.close);
      opener.watch(first, onReplaced: replacements.add);
      await first.seekTo(const Duration(seconds: 12));
      platform.failAfterStart(first);
      final again = (await replacements.stream.first)!;
      // Fails again where it resumed: it will not decode, so the rendition.
      platform.failAfterStart(again);
      final last = (await replacements.stream.first)!;
      expect(last.dataSource, 'https://store.test/rendition/1');
      expect(platform.seeks[platform.idOf(last)], const Duration(seconds: 12));
    });

    test('with nothing left to try the caller is told null', () async {
      final original = _Candidate('original', ServedTier.original);
      final opener = openerFor([original]);
      final first = await opener.open();
      platform.failing.add('https://store.test/original/2');
      final replaced = Completer<VideoPlayerController?>();
      opener.watch(first, onReplaced: replaced.complete);
      platform.failAfterStart(first);
      expect(await replaced.future, isNull);
      await Future.wait(releasing);
      expect(platform.disposed, contains(platform.idOf(first)));
    });

    test('tells where the player was, which a failed one no longer '
        'does', () async {
      final original = _Candidate('original', ServedTier.original);
      final opener = openerFor([original]);
      final first = await opener.open();
      expect(opener.lastSeen, isNull);
      opener.watch(first, onReplaced: (_) {});
      await first.seekTo(const Duration(seconds: 12));
      await first.play();
      // The reopened player never starts: the diver still sees the failed one.
      platform.silent.add('https://store.test/original/2');
      platform.failAfterStart(first);
      await pumpEventQueue();
      expect(first.value.position, Duration.zero);
      expect(opener.lastSeen, (at: const Duration(seconds: 12), play: true));
      opener.dispose();
    });

    group('of a file', () {
      late VideoPlaybackOpener opener;
      late VideoPlayerController player;
      late List<VideoPlayerController?> told;
      setUp(() async {
        told = [];
        opener = VideoPlaybackOpener(
          const FilePlayback('/videos/original.mp4'),
          release: release,
          file: file,
        );
        player = await opener.open();
        await player.seekTo(const Duration(seconds: 12));
      });

      test('says that it failed when asked to, and lets it go', () async {
        opener.watch(player, onReplaced: told.add, followFile: true);
        platform.failAfterStart(player);
        await pumpEventQueue();
        expect(told, [null]);
        expect(opener.lastSeen!.at, const Duration(seconds: 12));
        await Future.wait(releasing);
        expect(platform.disposed, {platform.idOf(player)});
      });

      test('leaves it alone otherwise', () async {
        opener.watch(player, onReplaced: told.add);
        platform.failAfterStart(player);
        await pumpEventQueue();
        expect(told, isEmpty);
        expect(platform.disposed, isEmpty);
      });
    });

    test('dispose during a reopen releases the late player', () async {
      final original = _Candidate('original', ServedTier.original);
      final opener = openerFor([original]);
      final first = await opener.open();
      var told = false;
      opener.watch(first, onReplaced: (_) => told = true);
      // The reopened player is still being created when the caller leaves.
      final gate = Completer<void>();
      platform.createGate = gate;
      platform.failAfterStart(first);
      await pumpEventQueue();
      opener.dispose();
      gate.complete();
      await pumpEventQueue();
      expect(told, isFalse);
      await Future.wait(releasing);
      expect(platform.disposed, contains(2));
      // The caller still holds the failed one and releases it itself.
      expect(platform.disposed, isNot(contains(1)));
    });
  });

  test('a reopen whose seek fails releases the player it opened', () async {
    final original = _Candidate('original', ServedTier.original);
    final opener = openerFor([original]);
    final first = await opener.open();
    await first.seekTo(const Duration(seconds: 12));
    platform.failingSeeks.add('https://store.test/original/2');
    await expectLater(
      opener.reopenAfterError(first),
      throwsA(isA<PlatformException>()),
    );
    await Future.wait(releasing);
    expect(platform.disposed, contains(2));
    expect(original.closed, original.opened);
  });

  test('a second error in a row returns null', () async {
    final original = _Candidate('original', ServedTier.original);
    final opener = openerFor([original]);
    final first = await opener.open();
    await first.seekTo(const Duration(seconds: 12));
    final next = await opener.reopenAfterError(first);
    // Fails again before playing on from where it resumed.
    expect(await opener.reopenAfterError(next!), isNull);
  });

  test('an error after playback moved on reopens again', () async {
    final original = _Candidate('original', ServedTier.original);
    final opener = openerFor([original]);
    final first = await opener.open();
    await first.seekTo(const Duration(seconds: 12));
    final next = await opener.reopenAfterError(first);
    await next!.seekTo(const Duration(seconds: 20));
    expect(await opener.reopenAfterError(next), isNotNull);
  });

  test('dispose closes relay URLs', () async {
    final original = _Candidate('original', ServedTier.original);
    final opener = openerFor([original]);
    final first = await opener.open();
    await opener.reopenAfterError(first);
    opener.dispose();
    expect(original.closed, original.opened);
  });

  group('volume', () {
    test('an opened stream takes the volume', () async {
      final opener = VideoPlaybackOpener(
        StreamPlayback([_Candidate('original', ServedTier.original).candidate]),
        release: release,
        network: network,
        volume: () => 0,
      );
      final controller = await opener.open();
      expect(controller.value.volume, 0.0);
    });

    test('an opened file takes the volume', () async {
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4'),
        release: release,
        network: network,
        file: file,
        volume: () => 0.4,
      );
      final controller = await opener.open();
      expect(controller.value.volume, 0.4);
    });

    test('reopen applies the volume before play', () async {
      var volume = 0.0;
      final opener = VideoPlaybackOpener(
        StreamPlayback([_Candidate('original', ServedTier.original).candidate]),
        release: release,
        network: network,
        volume: () => volume,
      );
      final first = await opener.open();
      await first.play();
      // The viewer's sound changed while the first player played.
      volume = 0.7;
      final next = await opener.reopenAfterError(first);
      final id = platform.idOf(next!);
      expect(platform.playing, contains(id));
      expect(platform.volumeAtFirstPlay(id), 0.7);
      expect(next.value.volume, 0.7);
    });

    // Issue #4817: a muted dive video must not stop the diver's music or
    // podcast, so players mix with other audio rather than take it over.
    test('a streamed player mixes with other audio', () async {
      final opener = VideoPlaybackOpener(
        StreamPlayback([_Candidate('original', ServedTier.original).candidate]),
        release: release,
      );
      final controller = await opener.open();
      addTearDown(controller.dispose);
      expect(platform.mixWithOthers, [true]);
    });

    test('a file player mixes with other audio', () async {
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4'),
        release: release,
      );
      final controller = await opener.open();
      addTearDown(controller.dispose);
      expect(platform.mixWithOthers, [true]);
    });

    test('without a volume a player keeps its default', () async {
      final opener = openerFor([_Candidate('original', ServedTier.original)]);
      final controller = await opener.open();
      expect(controller.value.volume, 1.0);
    });
  });

  test('a file plays from its path and is not reopened', () async {
    final opener = VideoPlaybackOpener(
      const FilePlayback('/videos/clip.mp4'),
      release: release,
      network: network,
      file: file,
    );
    final controller = await opener.open();
    expect(controller.dataSource, endsWith('/videos/clip.mp4'));
    expect(await opener.reopenAfterError(controller), isNull);
  });

  group('a file opened through its bookmark (issue #5492)', () {
    late List<String> leased;
    late List<String> released;

    setUp(() {
      leased = [];
      released = [];
    });

    Future<VideoFileLease?> lease({String? path, String? bookmarkRef}) async {
      leased.add(bookmarkRef ?? '');
      return VideoFileLease(
        '/scoped/clip.mp4',
        release: () async => released.add('/scoped/clip.mp4'),
      );
    }

    test('plays the leased file and holds it until dispose', () async {
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
        release: release,
        file: file,
        lease: lease,
      );
      final controller = await opener.open();
      expect(controller.dataSource, endsWith('/scoped/clip.mp4'));
      expect(leased, ['bm-1']);
      expect(released, isEmpty);
      opener.dispose();
      await pumpEventQueue();
      expect(released, ['/scoped/clip.mp4']);
    });

    test(
      'an opener disposed while it opens lets the lease go at once',
      () async {
        final gate = platform.createGate = Completer<void>();
        final opener = VideoPlaybackOpener(
          const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
          release: release,
          file: file,
          lease: lease,
        );
        final opening = opener.open();
        await pumpEventQueue();
        expect(leased, ['bm-1']);
        opener.dispose();
        await expectLater(
          opening.timeout(const Duration(seconds: 5)),
          throwsA(isA<StateError>()),
        );
        expect(released, ['/scoped/clip.mp4']);
        gate.complete();
        // Not held for a dispose that already came.
        opener.dispose();
        await pumpEventQueue();
        expect(released, ['/scoped/clip.mp4']);
      },
    );

    test('a release that throws is logged, not left unhandled', () async {
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
        release: release,
        file: file,
        lease: ({String? path, String? bookmarkRef}) async => VideoFileLease(
          '/scoped/clip.mp4',
          release: () async => throw StateError('no session'),
        ),
      );
      await opener.open();
      opener.dispose();
      await pumpEventQueue();
    });

    test('a file that fails to open lets its lease go', () async {
      // As video_player names a file: a drive letter on Windows.
      platform.failing.add(
        Uri.file(File('/scoped/clip.mp4').absolute.path).toString(),
      );
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
        release: release,
        file: file,
        lease: lease,
      );
      await expectLater(opener.open(), throwsA(isA<PlatformException>()));
      expect(released, ['/scoped/clip.mp4']);
    });

    test('a file with no bookmark takes no lease', () async {
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4'),
        release: release,
        file: file,
        lease: lease,
      );
      final controller = await opener.open();
      expect(controller.dataSource, endsWith('/videos/clip.mp4'));
      expect(leased, isEmpty);
    });

    test('a bookmark that never resolves fails rather than waits', () async {
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
        release: release,
        file: file,
        lease: ({String? path, String? bookmarkRef}) =>
            Completer<VideoFileLease?>().future,
        fileOpenTimeout: const Duration(milliseconds: 20),
      );
      await expectLater(opener.open(), throwsA(isA<TimeoutException>()));
      expect(created, isEmpty);
    });

    test('the resolve and the player share one time limit', () async {
      // The bookmark takes all but 10 ms of the limit, by a clock the test
      // moves on, and the player never opens: within a limit of its own it
      // would be waited for a minute more. Two real timers would race on a
      // busy machine.
      const limit = Duration(minutes: 1);
      var now = DateTime.utc(2026);
      final gate = platform.createGate = Completer<void>();
      // Let the hung player finish creating, so it can be disposed.
      addTearDown(gate.complete);
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
        release: release,
        file: file,
        lease: ({String? path, String? bookmarkRef}) async {
          now = now.add(limit - const Duration(milliseconds: 10));
          return const VideoFileLease('/scoped/clip.mp4');
        },
        fileOpenTimeout: limit,
      );
      await expectLater(
        withClock(Clock(() => now), opener.open).timeout(
          const Duration(seconds: 10),
          onTimeout: () =>
              throw StateError('the player got a limit of its own'),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('no lease to be had plays the plain path', () async {
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
        release: release,
        file: file,
        lease: ({String? path, String? bookmarkRef}) async => null,
      );
      final controller = await opener.open();
      expect(controller.dataSource, endsWith('/videos/clip.mp4'));
    });
  });

  test(
    'a file that never opens fails rather than waits (issue #5492)',
    () async {
      // The viewer shows "Failed to load video" for a throw; a player that
      // never answers would leave it spinning.
      final gate = platform.createGate = Completer<void>();
      // Let the hung player finish creating, so it can be disposed.
      addTearDown(gate.complete);
      final released = <String>[];
      final opener = VideoPlaybackOpener(
        const FilePlayback('/videos/clip.mp4', bookmarkRef: 'bm-1'),
        release: release,
        file: file,
        lease: ({String? path, String? bookmarkRef}) async => VideoFileLease(
          '/scoped/clip.mp4',
          release: () async => released.add('/scoped/clip.mp4'),
        ),
        fileOpenTimeout: const Duration(milliseconds: 20),
      );
      await expectLater(opener.open(), throwsA(isA<TimeoutException>()));
      expect(releasing, hasLength(1));
      expect(released, ['/scoped/clip.mp4']);
    },
  );

  test('a second error in a row moves on to the rendition', () async {
    // The original's metadata parses but it will not decode: reopening it
    // fails again where it was, so the rendition plays from there.
    final original = _Candidate('original', ServedTier.original);
    final rendition = _Candidate('rendition', ServedTier.rendition);
    final opener = openerFor([original, rendition]);
    final first = await opener.open();
    await first.seekTo(const Duration(seconds: 12));
    final again = await opener.reopenAfterError(first);
    final next = await opener.reopenAfterError(again!);
    expect(next, isNotNull);
    expect(next!.dataSource, 'https://store.test/rendition/1');
    expect(platform.seeks[platform.idOf(next)], const Duration(seconds: 12));
    expect(original.closed, original.opened);
  });

  test('an address opened after dispose is released at once', () async {
    final gate = Completer<void>();
    final closed = <Uri>[];
    final opener = VideoPlaybackOpener(
      StreamPlayback([
        StreamCandidate(
          tier: ServedTier.original,
          open: () async {
            await gate.future;
            return Uri.parse('https://store.test/late');
          },
          close: closed.add,
        ),
      ]),
      release: release,
      network: network,
      file: file,
    );
    final opening = opener.open();
    opener.dispose();
    gate.complete();
    await expectLater(opening, throwsA(isA<StateError>()));
    expect(closed, [Uri.parse('https://store.test/late')]);
  });

  test("a stream sends its candidate's headers", () async {
    final opener = VideoPlaybackOpener(
      StreamPlayback([
        StreamCandidate(
          tier: ServedTier.original,
          open: () async => Uri.parse('https://media.test/a/video/playback'),
          close: (_) {},
          headers: const {'x-api-key': 'REPLACE_ME'},
        ),
      ]),
      release: release,
      network: network,
      file: file,
    );
    await opener.open();
    expect(sentHeaders, [
      {'x-api-key': 'REPLACE_ME'},
    ]);
  });
}
