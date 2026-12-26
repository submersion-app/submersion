import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/screen_awake.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_video_cache.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_editing_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/media/presentation/widgets/original_download_view.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../../helpers/marine_life_id_off.dart';
import '../../../../helpers/test_database.dart';
import '../../../../support/fake_keychain_storage.dart';
import 'video_viewer_test_harness.dart';

/// Players told apart by what they play, each with a position of its own.
class _Players extends FakeVideoPlatform {
  final List<String> sources = [];
  final Map<int, Duration> positions = {};
  final Map<int, StreamController<VideoEvent>> _events = {};
  final Map<int, double> volumeOf = {};
  final Set<int> playingNow = {};
  final Set<int> released = {};

  /// Whether a source fails to open.
  bool Function(String uri) refuses = (_) => false;

  /// Whether a player that is asked to move refuses, and who did.
  var refusesSeek = false;
  final Set<int> refusedSeek = {};

  /// While set, a new player waits for it before it is ready.
  Completer<void>? readyGate;

  int get last => sources.length;
  String get source => sources.last;

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    created++;
    final uri = options.dataSource.uri ?? '';
    sources.add(uri);
    final id = sources.length;
    late final StreamController<VideoEvent> events;
    events = _events[id] = StreamController<VideoEvent>.broadcast(
      onListen: () async {
        await readyGate?.future;
        if (refuses(uri)) {
          events.addError(
            PlatformException(code: 'VideoError', message: 'refused'),
          );
          return;
        }
        events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(minutes: 3),
            size: const Size(640, 360),
            rotationCorrection: 0,
          ),
        );
      },
    );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async {
    disposed++;
    released.add(playerId);
    playingNow.remove(playerId);
  }

  @override
  Future<void> play(int playerId) async => playingNow.add(playerId);
  @override
  Future<void> pause(int playerId) async => playingNow.remove(playerId);
  @override
  Future<void> setVolume(int playerId, double volume) async =>
      volumeOf[playerId] = volume;
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    if (refusesSeek) {
      refusedSeek.add(playerId);
      throw PlatformException(code: 'seek');
    }
    positions[playerId] = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      positions[playerId] ?? Duration.zero;

  /// Fails the player on screen after it started, as a refused stream does.
  void failLast() => _events[last]!.addError(
    PlatformException(code: 'VideoError', message: 'refused'),
  );
}

class _Credentials extends Fake implements NetworkCredentialsService {
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => const {};
}

const _server = 'https://immich.example.test';
final _link = SynologyShareLink.tryParseShareLink(
  Uri.parse('https://nas.example.com:5001/mo/sharing/code1'),
)!;
final _conversion = _link.streamUri(id: 7, cacheKey: '7_1');
final _original = _link.originalUri(id: 7, cacheKey: '7_1');

MediaItem _immich([String id = 'v1']) => MediaItem(
  id: id,
  mediaType: MediaType.video,
  sourceType: MediaSourceType.serviceConnector,
  connectorAccountId: 'im1',
  remoteAssetId: 'asset-$id',
  takenAt: DateTime.utc(2026, 7, 1, 10),
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

final _synology = MediaItem(
  id: 'v1',
  mediaType: MediaType.video,
  sourceType: MediaSourceType.manifestEntry,
  url: _conversion.toString(),
  takenAt: DateTime.utc(2026, 7, 1, 10),
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

const _playback = '$_server/api/assets/asset-v1/video/playback';
const _uploaded = '$_server/api/assets/asset-v1/original';
const _failedNotice = 'The original could not be played';

/// Switching a server video between its versions in the viewer (issue
/// #6158).
void main() {
  // As in media_viewer_video_test.dart: the page is built inside runAsync.
  turnOffMarineLifeIdForEachTest();

  late SharedPreferences prefs;
  late Directory dir;
  late ImmichAccountAdapter adapter;
  late _Players players;
  late NetworkVideoCache cache;
  late List<StreamController<List<int>>> downloads;

  /// The length the server gives a download; null when it gives none.
  int? length;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dir = await Directory.systemTemp.createTemp('media_viewer_quality_');
    players = _Players();
    downloads = [];
    length = 4;
    adapter = ImmichAccountAdapter(
      credentials: AccountCredentialsStore(storage: InMemoryKeychain()),
      httpClient: MockClient((_) async => http.Response('', 500)),
    );
    await adapter.saveApiKey('im1', 'key');
    cache = NetworkVideoCache(
      client: MockClient.streaming((request, _) async {
        final body = StreamController<List<int>>();
        downloads.add(body);
        return http.StreamedResponse(
          body.stream,
          200,
          contentLength: length,
          headers: {'content-type': 'video/mp4'},
        );
      }),
      directory: () async => Directory(p.join(dir.path, 'videos')),
      headersFor: (_) async => null,
    );
  });

  tearDown(() async {
    for (final body in downloads) {
      unawaited(body.close());
    }
    await tearDownTestDatabase();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// Runs [action] and what follows from it on real time, as the page was
  /// built: work begun on the test's own clock would wait for it forever.
  Future<void> act(WidgetTester tester, [Future<void> Function()? action]) =>
      tester.runAsync(() async {
        await action?.call();
        // A tap over the gallery counts once its double tap's 300 ms are up.
        if (action != null) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await tester.pump();
      });

  Future<void> settle(WidgetTester tester) => act(tester);

  Future<void> pump(
    WidgetTester tester, {
    MediaItem? item,
    List<MediaItem>? items,
    PlayOriginals setting = PlayOriginals.never,
    VideoVersionSizes? sizes = const VideoVersionSizes(
      smaller: 10,
      original: 4080218931,
    ),
    Future<VideoVersionSizes?>? sizesLater,
    bool filesAsInTheApp = false,
  }) async {
    await pumpVideoViewer(
      tester,
      prefs,
      resolvedFile: filesAsInTheApp ? offDeviceFilePath : null,
      platform: players,
      mediaList: items ?? [item ?? _immich()],
      overrides: <Override>[
        immichAccountsProvider.overrideWith(
          (ref) async => [
            ConnectedAccount(
              id: 'im1',
              kind: AccountKind.immich,
              label: 'Immich',
              accountIdentifier: _server,
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          ],
        ),
        immichAccountAdapterProvider.overrideWithValue(adapter),
        networkCredentialsServiceProvider.overrideWithValue(_Credentials()),
        networkVideoCacheProvider.overrideWithValue(cache),
        videoVersionSizesProvider.overrideWith(
          (ref, item) => sizesLater ?? Future.value(sizes),
        ),
        // The video as stored, for its lock.
        photoRecordProvider.overrideWith(
          (ref, id) async => PhotoRecord(
            item: _immich(id),
            species: const [],
            people: const [],
          ),
        ),
        playOriginalsProvider.overrideWith(
          (ref) => PlayOriginalsNotifier.unstored(setting),
        ),
      ],
    );
    await settle(tester);
  }

  final button = find.byKey(const Key('videoQuality'));

  Future<void> pick(WidgetTester tester, String version) async {
    await act(tester, () => tester.tap(button));
    await act(
      tester,
      () => tester.tap(find.byKey(ValueKey('video_quality_$version'))),
    );
  }

  Finder label(String text) =>
      find.descendant(of: button, matching: find.text(text));

  group('the button', () {
    testWidgets('shows where there is a choice, with what plays', (
      tester,
    ) async {
      await pump(tester);
      expect(players.sources, [_playback]);
      expect(label('Auto'), findsOneWidget);
    });

    testWidgets('does not wait for a server slow to say how long the '
        'versions are', (tester) async {
      final answer = Completer<VideoVersionSizes?>();
      await pump(tester, sizesLater: answer.future);
      expect(label('Auto'), findsOneWidget);

      await act(
        tester,
        () async => answer.complete(
          const VideoVersionSizes(smaller: 10, original: 4080218931),
        ),
      );
      await act(tester, () => tester.tap(button));
      expect(find.text('3.8 GB'), findsOneWidget);
    });

    testWidgets('goes once the server says there is one file', (tester) async {
      final answer = Completer<VideoVersionSizes?>();
      await pump(tester, sizesLater: answer.future);
      expect(button, findsOneWidget);
      await act(
        tester,
        () async =>
            answer.complete(const VideoVersionSizes(smaller: 9, original: 9)),
      );
      expect(button, findsNothing);
    });

    testWidgets('never shows for a video with one version, asked or not', (
      tester,
    ) async {
      await pump(
        tester,
        item: _synology.copyWith(url: 'https://example.com/a.mp4'),
        sizesLater: Completer<VideoVersionSizes?>().future,
      );
      expect(button, findsNothing);
    });

    for (final (why, sizes) in [
      ('both are one file', const VideoVersionSizes(smaller: 9, original: 9)),
      (
        'the original is refused',
        const VideoVersionSizes(smaller: 9, originalRefused: true),
      ),
      ('the video has no versions', null),
    ]) {
      testWidgets('is not there when $why', (tester) async {
        await pump(tester, sizes: sizes);
        expect(players.sources, hasLength(1));
        expect(button, findsNothing);
      });
    }

    testWidgets('comes and goes with the controls in full screen', (
      tester,
    ) async {
      await pump(tester);
      await act(tester, () => tester.tap(find.byTooltip('Full screen')));
      expect(button, findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 300));
      await mouse.moveTo(const Offset(20, 310));
      await tester.pump();
      expect(button, findsOneWidget);
      await mouse.removePointer();
    });
  });

  group('switching', () {
    testWidgets('keeps the place, the sound, and that it plays', (
      tester,
    ) async {
      await pump(tester);
      players.positions[1] = const Duration(seconds: 42);
      await act(tester, () => tester.tapAt(const Offset(400, 300)));
      // The player reports its place every so often while it plays.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump();
      expect(players.playingNow, {1});

      // Playing hides the controls: a mouse move brings them back.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 300));
      await mouse.moveTo(const Offset(20, 310));
      await tester.pump();
      await pick(tester, 'original');
      await mouse.removePointer();

      expect(players.sources, [_playback, _uploaded]);
      expect(players.positions[2], const Duration(seconds: 42));
      expect(players.playingNow, {2});
      expect(players.volumeOf[2], players.volumeOf[1]);
      expect(players.released, {1});
      // A player still playing asks for its position on a timer.
      await act(tester, () => tester.pumpWidget(const SizedBox()));
    });

    testWidgets('still plays the version picked when it cannot be moved to '
        'the place', (tester) async {
      await pump(tester);
      players.positions[1] = const Duration(seconds: 42);
      players.refusesSeek = true;
      await pick(tester, 'original');
      expect(players.sources, [_playback, _uploaded]);
      expect(label('Original'), findsOneWidget);
      expect(find.text(_failedNotice), findsNothing);
      expect(players.refusedSeek, {2});
    });

    testWidgets('leaves a paused video paused, and goes back', (tester) async {
      await pump(tester);
      await pick(tester, 'original');
      expect(players.source, _uploaded);
      expect(players.playingNow, isEmpty);
      expect(label('Original'), findsOneWidget);

      await pick(tester, 'auto');
      expect(players.source, _playback);
      expect(label('Auto'), findsOneWidget);
    });

    testWidgets('leaves the space bar playing and pausing the video', (
      tester,
    ) async {
      await pump(tester);
      await pick(tester, 'original');
      await act(tester, () => tester.sendKeyEvent(LogicalKeyboardKey.space));
      expect(players.playingNow, {2});
      // A player still playing asks for its position on a timer.
      await act(tester, () => tester.pumpWidget(const SizedBox()));
    });
  });

  /// Plays the video on screen up to [at], and brings the controls back.
  Future<void> playTo(WidgetTester tester, Duration at) async {
    final player = players.last;
    players.positions[player] = at;
    await act(tester, () => tester.tapAt(const Offset(400, 300)));
    // The player reports its place every so often while it plays.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump();
    expect(players.playingNow, {player});
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 300));
    await mouse.moveTo(const Offset(20, 310));
    await tester.pump();
    await mouse.removePointer();
  }

  testWidgets('switching while a failed stream is opened again goes on where '
      'it was', (tester) async {
    await pump(tester, setting: PlayOriginals.always);
    await playTo(tester, const Duration(seconds: 42));
    // The server does not answer again.
    final gate = players.readyGate = Completer<void>();
    await act(tester, () async => players.failLast());
    expect(players.sources, [_uploaded, _uploaded]);

    players.readyGate = null;
    await pick(tester, 'auto');
    expect(players.source, _playback);
    expect(players.positions[3], const Duration(seconds: 42));
    expect(players.playingNow, contains(3));
    gate.complete();
    // A player still playing asks for its position on a timer.
    await act(tester, () => tester.pumpWidget(const SizedBox()));
  });

  group('a playing video switched does not play on', () {
    /// Switches a playing video, does [meanwhile] while the other version
    /// opens, and lets it open.
    Future<void> switchDuring(
      WidgetTester tester,
      Future<void> Function() meanwhile,
    ) async {
      tester.view
        ..physicalSize = const Size(1600, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester);
      await act(
        tester,
        () => tester.tap(find.byKey(const ValueKey('viewer_unlock'))),
      );
      await playTo(tester, const Duration(seconds: 42));
      final gate = players.readyGate = Completer<void>();
      await pick(tester, 'original');
      expect(players.source, _uploaded);
      await act(tester, meanwhile);
      await act(tester, () async => gate.complete());
      expect(players.positions[2], const Duration(seconds: 42));
      expect(players.released, {1});
    }

    testWidgets('under the boxes of people tag mode', (tester) async {
      await switchDuring(
        tester,
        () => tester.tap(find.byKey(const ValueKey('viewer_people'))),
      );
      expect(find.text('Tap a person to tag them'), findsOneWidget);
      expect(players.playingNow, isEmpty);
    });

    testWidgets('while another app is in front', (tester) async {
      void become(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      const away = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      const back = [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ];
      addTearDown(() => become(back));
      await switchDuring(tester, () async => become(away));
      expect(players.playingNow, isEmpty);
    });
  });

  group('an original that does not play', () {
    testWidgets('is said when it was picked, and the smaller copy plays', (
      tester,
    ) async {
      players.refuses = (uri) => uri == _uploaded;
      await pump(tester);
      await pick(tester, 'original');
      expect(players.sources, [_playback, _uploaded, _playback]);
      expect(label('Auto'), findsOneWidget);
      expect(find.text(_failedNotice), findsOneWidget);
    });

    testWidgets('that never opens can be left for the smaller copy', (
      tester,
    ) async {
      await pump(tester);
      final gate = players.readyGate = Completer<void>();
      await pick(tester, 'original');
      expect(players.source, _uploaded);
      await tester.runAsync(
        () => Future<void>.delayed(OriginalDownloadView.offerAfter),
      );
      await tester.pump();
      players.readyGate = null;
      await act(tester, () => tester.tap(find.text('Play smaller copy')));
      expect(players.source, _playback);
      expect(label('Auto'), findsOneWidget);
      expect(find.text(_failedNotice), findsNothing);
      // The original stops loading at once, not when it is ready.
      expect(players.released, {1, 2});

      // Its failing after all opens nothing more.
      players.refuses = (uri) => uri == _uploaded;
      await act(tester, () async => gate.complete());
      expect(players.sources, [_playback, _uploaded, _playback]);
      expect(players.released, {1, 2});
      expect(label('Auto'), findsOneWidget);
    });

    testWidgets('is not said when only the default asked for it', (
      tester,
    ) async {
      players.refuses = (uri) => uri == _uploaded;
      await pump(tester, setting: PlayOriginals.always);
      expect(players.sources, [_uploaded, _playback]);
      expect(label('Auto'), findsOneWidget);
      expect(find.text(_failedNotice), findsNothing);
    });

    testWidgets('part way through leads to the smaller copy too', (
      tester,
    ) async {
      await pump(tester, setting: PlayOriginals.always);
      expect(label('Original'), findsOneWidget);
      players.refuses = (uri) => uri == _uploaded;
      await act(tester, () async => players.failLast());
      expect(players.source, _playback);
      expect(label('Auto'), findsOneWidget);
    });
  });

  group("a share's original", () {
    Future<void> arrive(WidgetTester tester) => act(tester, () async {
      downloads.last.add([1, 2, 3, 4]);
      unawaited(downloads.last.close());
    });

    testWidgets('shows how far its download has got, then plays', (
      tester,
    ) async {
      await pump(tester, item: _synology);
      await pick(tester, 'original');
      expect(downloads, hasLength(1));
      expect(find.text('Downloading original, 0%'), findsOneWidget);
      await act(tester, () async => downloads.last.add([1, 2]));
      expect(find.text('Downloading original, 50%'), findsOneWidget);
      await act(tester, () async {
        downloads.last.add([3, 4]);
        unawaited(downloads.last.close());
      });
      expect(players.source, contains(NetworkVideoCache.fileNameOf(_original)));
      expect(label('Original'), findsOneWidget);
    });

    testWidgets('still downloading from an earlier visit is not taken for '
        'the smaller copy that loads now', (tester) async {
      await act(tester, () async => unawaited(cache.fileFor(_original)));
      await pump(tester, item: _synology, filesAsInTheApp: true);
      expect(downloads, hasLength(2));
      expect(cache.isDownloading(_original), isTrue);
      expect(find.textContaining('Downloading original'), findsNothing);
      expect(find.text('Play smaller copy'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await arrive(tester);
      expect(
        players.source,
        contains(NetworkVideoCache.fileNameOf(_conversion)),
      );
      expect(label('Auto'), findsOneWidget);
      await act(tester, () async => cache.cancel(_original));
    });

    testWidgets('keeps the screen on for as long as its download is '
        'watched', (tester) async {
      final screenOn = <bool>[];
      ScreenAwake.debugToggle = ({required bool enable}) async =>
          screenOn.add(enable);
      addTearDown(ScreenAwake.debugReset);

      await pump(tester, item: _synology);
      expect(screenOn, isEmpty);
      await pick(tester, 'original');
      expect(screenOn, [true]);
      await arrive(tester);
      expect(label('Original'), findsOneWidget);
      expect(screenOn, [true, false]);
    });

    testWidgets('lets the screen go off once the viewer is left', (
      tester,
    ) async {
      final screenOn = <bool>[];
      ScreenAwake.debugToggle = ({required bool enable}) async =>
          screenOn.add(enable);
      addTearDown(ScreenAwake.debugReset);

      await pump(tester, item: _synology);
      await pick(tester, 'original');
      await act(tester, () => tester.pumpWidget(const SizedBox()));
      expect(screenOn, [true, false]);
      // The download goes on by itself, with nobody watching it.
      await arrive(tester);
      expect(screenOn, [true, false]);
    });

    testWidgets('says it downloads when the server gives no size, and can '
        'be left', (tester) async {
      length = null;
      await pump(tester, item: _synology);
      await pick(tester, 'original');
      await act(tester, () async => downloads.last.add([1, 2]));
      expect(find.text('Downloading original'), findsOneWidget);
      await act(tester, () => tester.tap(find.text('Play smaller copy')));
      expect(label('Auto'), findsOneWidget);
    });

    testWidgets('"Play smaller copy" stops the download', (tester) async {
      await pump(tester, item: _synology);
      await pick(tester, 'original');
      await act(tester, () => tester.tap(find.text('Play smaller copy')));
      expect(players.last, 2);
      expect(players.source, isNot(contains(cachedName)));
      expect(label('Auto'), findsOneWidget);
      expect(find.text(_failedNotice), findsNothing);
      expect(cache.progressOf(_original), isNull);
    });

    for (final (how, setting) in [
      ('picked by hand', PlayOriginals.never),
      ('played by default', PlayOriginals.always),
    ]) {
      testWidgets('$how leads back to the conversion on Auto', (tester) async {
        await pump(
          tester,
          item: _synology,
          setting: setting,
          filesAsInTheApp: true,
        );
        await arrive(tester);
        if (setting == PlayOriginals.never) {
          await pick(tester, 'original');
          await arrive(tester);
        }
        expect(players.source, contains(cachedName));
        expect(label('Original'), findsOneWidget);

        await pick(tester, 'auto');
        if (setting == PlayOriginals.always) await arrive(tester);
        expect(
          players.source,
          contains(NetworkVideoCache.fileNameOf(_conversion)),
        );
        expect(label('Auto'), findsOneWidget);
      });
    }

    testWidgets('that fails part way leads to the conversion, where it '
        'was', (tester) async {
      await pump(tester, item: _synology);
      await pick(tester, 'original');
      await arrive(tester);
      expect(players.source, contains(cachedName));
      await playTo(tester, const Duration(seconds: 42));

      await act(tester, () async => players.failLast());
      expect(players.last, 3);
      expect(players.source, isNot(contains(cachedName)));
      expect(players.positions[3], const Duration(seconds: 42));
      expect(players.playingNow, contains(3));
      expect(players.released, {1, 2});
      expect(find.text(_failedNotice), findsOneWidget);
      // A player still playing asks for its position on a timer.
      await act(tester, () => tester.pumpWidget(const SizedBox()));
    });

    testWidgets('that is here but will not open plays the conversion', (
      tester,
    ) async {
      players.refuses = (uri) =>
          uri.contains(NetworkVideoCache.fileNameOf(_original));
      await pump(tester, item: _synology);
      players.positions[1] = const Duration(seconds: 42);
      await pick(tester, 'original');
      await arrive(tester);
      expect(players.last, 3);
      expect(label('Auto'), findsOneWidget);
      expect(find.text(_failedNotice), findsOneWidget);
    });
  });

  testWidgets('swiping on while the original opens releases its player', (
    tester,
  ) async {
    await pump(tester, items: [_immich(), _immich('v2'), _immich('v3')]);
    final gate = players.readyGate = Completer<void>();
    await pick(tester, 'original');
    expect(players.source, _uploaded);

    await act(tester, () => tester.sendKeyEvent(LogicalKeyboardKey.arrowRight));
    expect(players.released, {1, 2});
    await act(tester, () async {
      players.readyGate = null;
      gate.complete();
    });

    // Only the second video's player is left.
    expect(players.source, contains('asset-v2'));
    expect(players.created - players.released.length, 1);
    expect(players.released, containsAll(<int>[1, 2]));
    // The page next to it is still built, without a button of its own.
    expect(label('Auto'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

final cachedName = NetworkVideoCache.fileNameOf(_original);
