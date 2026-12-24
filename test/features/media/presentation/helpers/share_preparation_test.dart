import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/color/color_adjustment.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/connector_video_share.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/media/presentation/providers/color_correction_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

MediaItem _item(
  String id, {
  MediaType type = MediaType.video,
  ColorAdjustment? adjustment,
  MediaSourceType source = MediaSourceType.platformGallery,
}) => MediaItem(
  id: id,
  diveId: 'd1',
  mediaType: type,
  sourceType: source,
  originalFilename: type == MediaType.video ? '$id.mov' : '$id.jpg',
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  durationSeconds: 10,
  colorAdjustment: adjustment,
);

const _warm = ColorAdjustment(warmth: 0.5);

enum _Outcome { ok, fail, unsupported, waitForCancel, systemCancel }

class _FakeEncoder implements ColorEncoder {
  _FakeEncoder(this.outcomes);
  final List<_Outcome> outcomes;
  final calls = <({String source, String output, ColorTimeline timeline})>[];

  @override
  Future<void> encodeWithColor({
    required File source,
    required File output,
    required ColorTimeline timeline,
    ColorEncodeCancel? cancel,
    void Function(double fraction)? onProgress,
    OverlayTimeline? overlay,
    int? outputShortSide,
  }) async {
    calls.add((source: source.path, output: output.path, timeline: timeline));
    final outcome = outcomes[calls.length - 1];
    onProgress?.call(0.5);
    switch (outcome) {
      case _Outcome.ok:
        await output.writeAsBytes([1, 2, 3]);
      case _Outcome.fail:
        throw const TranscodeException('encoder error');
      case _Outcome.unsupported:
        throw const TranscodeUnsupportedException('8K');
      case _Outcome.waitForCancel:
        await cancel!.whenCancelled;
        throw const TranscodeCancelledException();
      case _Outcome.systemCancel:
        throw const TranscodeCancelledException();
    }
  }
}

/// Issue #3521: share files are prepared, corrected videos re-encoded.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('share_prep_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          pathChannel,
          (call) async =>
              call.method == 'getTemporaryDirectory' ? temp.path : null,
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await temp.delete(recursive: true);
  });

  Future<T> withRef<T>(
    WidgetTester tester,
    Future<T> Function(WidgetRef ref) body, {
    ColorEncoder? encoder,
    bool noEncoder = false,
    Future<bool> Function()? linuxLook,
    String? Function(MediaItem)? pathFor,
    bool pathThrows = false,
    bool accessOpens = true,
    String? throwsFor,
    ConnectorVideoShare? connectorVideo,
    Uint8List? connectorOriginal,
    Uint8List? connectorRendition,
    List<String?>? trackPaths,
    List<String>? bytesReads,
  }) async {
    late WidgetRef widgetRef;
    ResolvedAssetResult resolved(Uint8List bytes) =>
        ResolvedAssetResult(bytes: bytes, status: ResolutionStatus.resolved);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (connectorOriginal != null)
            exportBytesProvider.overrideWith(
              (ref, item) async => resolved(connectorOriginal),
            ),
          if (bytesReads != null)
            exportBytesProvider.overrideWith((ref, item) async {
              bytesReads.add(item.id);
              return resolved(Uint8List.fromList([1]));
            }),
          if (connectorRendition != null)
            mediaBytesProvider.overrideWith(
              (ref, item) async => resolved(connectorRendition),
            ),
          if (connectorVideo != null)
            connectorVideoShareProvider.overrideWithValue(connectorVideo),
          // The files a colour track was asked to be built from; none is.
          if (trackPaths != null) ...[
            videoColorTrackProvider.overrideWith((ref, key) async {
              trackPaths.add(key.path);
              return null;
            }),
            resolvedThumbnailProvider.overrideWith(
              (ref, item) async => const ResolvedAssetResult(
                status: ResolutionStatus.unavailable,
              ),
            ),
          ],
          diverAutoColorCorrectionProvider.overrideWithValue(false),
          if (linuxLook == null)
            colorEncoderProvider.overrideWithValue(noEncoder ? null : encoder)
          else ...[
            isLinuxPlatformProvider.overrideWithValue(true),
            ffmpegProbeProvider.overrideWithValue(linuxLook),
            colorEncoderProvider.overrideWith(
              (ref) => linuxFfmpegEncodes ? encoder : null,
            ),
          ],
          resolvedFilePathProvider.overrideWith((ref, item) async {
            if (pathThrows) throw StateError('store offline');
            return pathFor != null ? pathFor(item) : '/videos/${item.id}.mov';
          }),
          resolvedFullResolutionProvider.overrideWith((ref, item) async {
            if (item.id == throwsFor) throw StateError('resolve failed');
            return ResolvedAssetResult(
              bytes: Uint8List.fromList(item.id.codeUnits),
              status: ResolutionStatus.resolved,
            );
          }),
          videoFileAccessProvider.overrideWithValue(
            <R>({path, bookmarkRef, required read}) async =>
                path == null || !accessOpens ? null : read(path),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    return (await tester.runAsync(() => body(widgetRef))) as T;
  }

  Future<bool> exists(WidgetTester tester, String path) async =>
      (await tester.runAsync(() => File(path).exists()))!;

  testWidgets("uncorrected items keep today's files and never encode", (
    tester,
  ) async {
    final encoder = _FakeEncoder([]);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1'), _item('p1', type: MediaType.photo)],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: encoder,
    );
    final ready = result as ShareReady;
    expect(encoder.calls, isEmpty);
    expect(ready.failedVideos, isEmpty);
    expect(ready.files.map((f) => f.name), ['v1.mov', 'p1.jpg']);
  });

  group('a photo service video', () {
    MediaItem immichVideo({ColorAdjustment? adjustment}) => _item(
      'iv',
      adjustment: adjustment,
      source: MediaSourceType.serviceConnector,
    );

    testWidgets('goes out as its downloaded original, not the poster', (
      tester,
    ) async {
      final downloaded = p.join(temp.path, 'iv.mov');
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [immichVideo()],
          onProgress: (_) {},
          cancel: ColorEncodeCancel(),
        ),
        encoder: _FakeEncoder([]),
        connectorVideo: (_, {cancelled}) async => File(downloaded),
      );
      final ready = result as ShareReady;
      expect(ready.files.single.path, downloaded);
      expect(ready.files.single.name, 'iv.mov');
      expect(ready.failedVideos, isEmpty);
    });

    testWidgets('with a correction is encoded from the download', (
      tester,
    ) async {
      final downloaded = p.join(temp.path, 'iv.mov');
      final encoder = _FakeEncoder([_Outcome.ok]);
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [immichVideo(adjustment: _warm)],
          onProgress: (_) {},
          cancel: ColorEncodeCancel(),
        ),
        encoder: encoder,
        connectorVideo: (_, {cancelled}) async => File(downloaded),
      );
      final ready = result as ShareReady;
      expect(encoder.calls.single.source, downloaded);
      expect(ready.files.single.name, 'iv.mp4');
    });

    // The download is the whole original, gigabytes for a long clip: it is
    // kept only while it may still go out.
    File download() => File(p.join(temp.path, 'iv.mov'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);

    testWidgets('with a correction made, its download is deleted: the copy '
        'is what goes out', (tester) async {
      final downloaded = download();
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [immichVideo(adjustment: _warm)],
          onProgress: (_) {},
          cancel: ColorEncodeCancel(),
        ),
        encoder: _FakeEncoder([_Outcome.ok]),
        connectorVideo: (_, {cancelled}) async => downloaded,
      );
      final ready = result as ShareReady;
      expect(ready.files.single.name, 'iv.mp4');
      expect(await exists(tester, downloaded.path), isFalse);
      expect(ready.correctedCopies.map((f) => f.path), [
        isNot(downloaded.path),
      ]);
    });

    testWidgets('with a correction that failed, its download stays for the '
        'original and goes with the copies if the diver declines', (
      tester,
    ) async {
      final downloaded = download();
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [immichVideo(adjustment: _warm)],
          onProgress: (_) {},
          cancel: ColorEncodeCancel(),
        ),
        encoder: _FakeEncoder([_Outcome.fail]),
        connectorVideo: (_, {cancelled}) async => downloaded,
      );
      final ready = result as ShareReady;
      expect(ready.failedVideos.single.id, 'iv');
      expect(await exists(tester, downloaded.path), isTrue);
      expect(
        ready.correctedCopies.map((f) => f.path),
        contains(downloaded.path),
      );
    });

    testWidgets('a share cancelled during its correction deletes its '
        'download', (tester) async {
      final downloaded = download();
      final result = await withRef(
        tester,
        (ref) {
          final cancel = ColorEncodeCancel();
          return prepareShareFiles(
            ref,
            [immichVideo(adjustment: _warm)],
            onProgress: (p) {
              if (p.fraction != null) cancel.cancel();
            },
            cancel: cancel,
          );
        },
        encoder: _FakeEncoder([_Outcome.waitForCancel]),
        connectorVideo: (_, {cancelled}) async => downloaded,
      );
      expect(result, isA<ShareCancelled>());
      expect(await exists(tester, downloaded.path), isFalse);
    });

    // A long clip's original takes minutes to arrive: Cancel stops the
    // download itself and the share goes no further.
    testWidgets('a share cancelled during its download stops it and goes no '
        'further', (tester) async {
      final encoder = _FakeEncoder([_Outcome.waitForCancel]);
      Future<void>? stoppedBy;
      final result = await withRef(
        tester,
        (ref) {
          final cancel = ColorEncodeCancel();
          return prepareShareFiles(
            ref,
            [immichVideo(adjustment: _warm)],
            // Reported as the video's turn begins, before its download.
            onProgress: (_) => cancel.cancel(),
            cancel: cancel,
          );
        },
        encoder: encoder,
        connectorVideo: (_, {cancelled}) async {
          stoppedBy = cancelled;
          // A download that never ends on its own.
          if (cancelled == null) return download();
          await cancelled;
          return null;
        },
      );
      expect(result, isA<ShareCancelled>());
      expect(stoppedBy, isNotNull);
      expect(encoder.calls, isEmpty);
    });

    // Shared with a corrected video, the progress dialog and its Cancel
    // show while this one downloads too.
    testWidgets('with no correction, a share cancelled during its download '
        'stops it and goes no further', (tester) async {
      final encoder = _FakeEncoder([_Outcome.ok]);
      final cancel = ColorEncodeCancel();
      Future<void>? stoppedBy;
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [immichVideo(), _item('v1', adjustment: _warm)],
          onProgress: (_) {},
          cancel: cancel,
        ),
        encoder: encoder,
        connectorVideo: (_, {cancelled}) async {
          stoppedBy = cancelled;
          cancel.cancel();
          if (cancelled == null) return download();
          await cancelled;
          return null;
        },
      );
      expect(result, isA<ShareCancelled>());
      expect(stoppedBy, isNotNull);
      expect(encoder.calls, isEmpty);
    });

    testWidgets('with no correction, its download goes with the copies when '
        'the share is cancelled after it', (tester) async {
      final downloaded = download();
      final result = await withRef(
        tester,
        (ref) {
          final cancel = ColorEncodeCancel();
          return prepareShareFiles(
            ref,
            [immichVideo(), _item('v1', adjustment: _warm)],
            onProgress: (p) {
              if (p.fraction != null) cancel.cancel();
            },
            cancel: cancel,
          );
        },
        encoder: _FakeEncoder([_Outcome.waitForCancel]),
        connectorVideo: (_, {cancelled}) async => downloaded,
      );
      expect(result, isA<ShareCancelled>());
      expect(await exists(tester, downloaded.path), isFalse);
    });

    testWidgets('a share with one shows the progress dialog, which can be '
        'cancelled', (tester) async {
      final shows = await withRef(
        tester,
        (ref) async => (
          plain: shareShowsVideoProgress(ref, [
            _item('p1', type: MediaType.photo),
            _item('v1'),
          ]),
          withImmich: shareShowsVideoProgress(ref, [
            _item('p1', type: MediaType.photo),
            immichVideo(),
          ]),
          corrected: shareShowsVideoProgress(ref, [
            _item('v1', adjustment: _warm),
          ]),
        ),
      );
      expect(shows, (plain: false, withImmich: true, corrected: true));
    });

    // The viewer streams it, so it has no frames to correct by and uses the
    // poster's colour: the shared copy is corrected the same way, though it
    // is encoded from the download.
    testWidgets('with the automatic fix, is corrected as the viewer draws it, '
        'not by the download\'s frames', (tester) async {
      final downloaded = p.join(temp.path, 'iv.mov');
      final encoder = _FakeEncoder([_Outcome.ok]);
      final trackPaths = <String?>[];
      final auto =
          immichVideo(
            adjustment: const ColorAdjustment(autoOverride: true),
          ).copyWith(
            enrichment: MediaEnrichment(
              id: 'e1',
              mediaId: 'iv',
              diveId: 'd1',
              depthMeters: 12,
              matchConfidence: MatchConfidence.exact,
              createdAt: DateTime.utc(2026),
            ),
          );
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [auto],
          onProgress: (_) {},
          cancel: ColorEncodeCancel(),
        ),
        encoder: encoder,
        connectorVideo: (_, {cancelled}) async => File(downloaded),
        trackPaths: trackPaths,
      );
      expect(result, isA<ShareReady>());
      // Asked, with no file, as the viewer asks.
      expect(trackPaths, [null]);
    });

    // Not had at all (offline, no key here): no correction failed, and no
    // original could go out in its place, so the diver is not offered one.
    testWidgets('with a correction, that cannot be fetched is not offered as '
        'a failed correction', (tester) async {
      final encoder = _FakeEncoder([]);
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [immichVideo(adjustment: _warm), _item('p1', type: MediaType.photo)],
          onProgress: (_) {},
          cancel: ColorEncodeCancel(),
        ),
        encoder: encoder,
        connectorVideo: (_, {cancelled}) async => null,
      );
      final ready = result as ShareReady;
      expect(ready.failedVideos, isEmpty);
      expect(ready.files.map((f) => f.name), ['p1.jpg']);
      expect(encoder.calls, isEmpty);
    });

    testWidgets('that cannot be fetched shares nothing in its place', (
      tester,
    ) async {
      final result = await withRef(
        tester,
        (ref) => prepareShareFiles(
          ref,
          [immichVideo(), _item('p1', type: MediaType.photo)],
          onProgress: (_) {},
          cancel: ColorEncodeCancel(),
        ),
        encoder: _FakeEncoder([]),
        connectorVideo: (_, {cancelled}) async => null,
      );
      final ready = result as ShareReady;
      expect(ready.files.map((f) => f.name), ['p1.jpg']);
    });
  });

  testWidgets('a corrected video is encoded to share/<id>/<stem>.mp4', (
    tester,
  ) async {
    final encoder = _FakeEncoder([_Outcome.ok]);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm)],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: encoder,
    );
    final ready = result as ShareReady;
    final call = encoder.calls.single;
    expect(call.source, '/videos/v1.mov');
    expect(call.output, p.join(temp.path, 'share', 'v1', 'v1.mp4'));
    expect(call.timeline.keys, hasLength(1));
    expect(ready.files.single.path, call.output);
    expect(ready.files.single.mimeType, 'video/mp4');
    expect(ready.files.single.name, 'v1.mp4');
  });

  testWidgets('progress reports index of total and fraction', (tester) async {
    final seen = <(int, int, double?)>[];
    await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [
          _item('v1', adjustment: _warm),
          _item('p1', type: MediaType.photo),
          _item('v2', adjustment: _warm),
        ],
        onProgress: (p) => seen.add((p.index, p.total, p.fraction)),
        cancel: ColorEncodeCancel(),
      ),
      encoder: _FakeEncoder([_Outcome.ok, _Outcome.ok]),
    );
    expect(seen, [(1, 2, null), (1, 2, 0.5), (2, 2, null), (2, 2, 0.5)]);
  });

  testWidgets('a failing video is listed and later items still prepared', (
    tester,
  ) async {
    final v1 = _item('v1', adjustment: _warm);
    final v2 = _item('v2', adjustment: _warm);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [v1, v2, _item('p1', type: MediaType.photo)],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: _FakeEncoder([_Outcome.unsupported, _Outcome.ok]),
    );
    final ready = result as ShareReady;
    expect(ready.failedVideos, [v1]);
    expect(ready.files.map((f) => f.name), ['v2.mp4', 'p1.jpg']);
  });

  testWidgets('a failing encode leaves no partial or tmp file', (tester) async {
    final out = p.join(temp.path, 'share', 'v1', 'v1.mp4');
    await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm)],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: _FakeEncoder([_Outcome.fail]),
    );
    expect(await exists(tester, out), isFalse);
    expect(await exists(tester, '$out.tmp'), isFalse);
  });

  testWidgets('no encoder on this platform lists the video as failed', (
    tester,
  ) async {
    final v1 = _item('v1', adjustment: _warm);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [v1],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      noEncoder: true,
    );
    expect((result as ShareReady).failedVideos, [v1]);
  });

  testWidgets('an ffmpeg installed since the last look is used at once', (
    tester,
  ) async {
    addTearDown(resetLinuxFfmpegFound);
    final encoder = _FakeEncoder([_Outcome.ok]);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm)],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: encoder,
      linuxLook: () async {
        await Future<void>.delayed(Duration.zero);
        return linuxFfmpegEncodes = true;
      },
    );
    expect((result as ShareReady).failedVideos, isEmpty);
    expect(result.files, hasLength(1));
  });

  testWidgets('without one it is looked for once a share', (tester) async {
    var looks = 0;
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm), _item('v2', adjustment: _warm)],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      linuxLook: () async {
        looks++;
        return false;
      },
    );
    expect((result as ShareReady).failedVideos, hasLength(2));
    expect(looks, 1);
  });

  testWidgets('an unreachable file lists the video as failed', (tester) async {
    final v1 = _item('v1', adjustment: _warm);
    final encoder = _FakeEncoder([]);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [v1],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: encoder,
      pathFor: (_) => null,
    );
    expect((result as ShareReady).failedVideos, [v1]);
    expect(encoder.calls, isEmpty);
  });

  testWidgets('cancel stops the encode and deletes written copies', (
    tester,
  ) async {
    final first = p.join(temp.path, 'share', 'v1', 'v1.mp4');
    final result = await withRef(tester, (ref) {
      // Made inside the real-async body: a Completer created in the
      // fake-async test zone completes through microtasks that never run
      // during runAsync.
      final cancel = ColorEncodeCancel();
      return prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm), _item('v2', adjustment: _warm)],
        onProgress: (p) {
          if (p.index == 2 && p.fraction != null) cancel.cancel();
        },
        cancel: cancel,
      );
    }, encoder: _FakeEncoder([_Outcome.ok, _Outcome.waitForCancel]));
    expect(result, isA<ShareCancelled>());
    expect(await exists(tester, first), isFalse);
  });

  testWidgets('failure after leaving the foreground is ShareInterrupted', (
    tester,
  ) async {
    var trips = 0;
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm)],
        // The app goes away while the encode runs.
        onProgress: (p) {
          if (p.fraction != null) trips++;
        },
        cancel: ColorEncodeCancel(),
        backgroundEntries: () => trips,
      ),
      encoder: _FakeEncoder([_Outcome.fail]),
    );
    expect(result, isA<ShareInterrupted>());
  });

  testWidgets('a failure after an earlier trip away is still a failure', (
    tester,
  ) async {
    final v2 = _item('v2', adjustment: _warm);
    var trips = 0;
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm), v2],
        // The app goes away during the first encode only.
        onProgress: (p) {
          if (p.index == 1 && p.fraction != null) trips++;
        },
        cancel: ColorEncodeCancel(),
        backgroundEntries: () => trips,
      ),
      encoder: _FakeEncoder([_Outcome.ok, _Outcome.unsupported]),
    );
    expect((result as ShareReady).failedVideos, [v2]);
  });

  testWidgets('a cancel the diver did not ask for is ShareInterrupted', (
    tester,
  ) async {
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm)],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: _FakeEncoder([_Outcome.systemCancel]),
    );
    expect(result, isA<ShareInterrupted>());
  });

  testWidgets('a correction that comes out as nothing shares the original', (
    tester,
  ) async {
    // Auto switched off for this clip and no sliders moved: it may need
    // correcting by the look of it, but nothing would change.
    final encoder = _FakeEncoder([]);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [_item('v1', adjustment: const ColorAdjustment(autoOverride: false))],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: encoder,
    );
    expect(encoder.calls, isEmpty);
    expect((result as ShareReady).files.single.name, 'v1.mov');
  });

  testWidgets('a file that cannot be opened lists the video as failed', (
    tester,
  ) async {
    final v1 = _item('v1', adjustment: _warm);
    final encoder = _FakeEncoder([]);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [v1],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: encoder,
      accessOpens: false,
    );
    expect((result as ShareReady).failedVideos, [v1]);
    expect(encoder.calls, isEmpty);
  });

  testWidgets('a path that fails to resolve lists the video as failed', (
    tester,
  ) async {
    final v1 = _item('v1', adjustment: _warm);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [v1],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      encoder: _FakeEncoder([]),
      pathThrows: true,
    );
    expect((result as ShareReady).failedVideos, [v1]);
  });

  testWidgets('a cancel before anything starts prepares nothing', (
    tester,
  ) async {
    final encoder = _FakeEncoder([]);
    final result = await withRef(tester, (ref) {
      final cancel = ColorEncodeCancel()..cancel();
      return prepareShareFiles(
        ref,
        [_item('v1', adjustment: _warm)],
        onProgress: (_) {},
        cancel: cancel,
      );
    }, encoder: encoder);
    expect(result, isA<ShareCancelled>());
    expect(encoder.calls, isEmpty);
  });

  testWidgets('a resolve that throws later deletes written copies', (
    tester,
  ) async {
    final first = p.join(temp.path, 'share', 'v1', 'v1.mp4');
    Object? error;
    await withRef(
      tester,
      (ref) async {
        try {
          await prepareShareFiles(
            ref,
            [
              _item('v1', adjustment: _warm),
              _item('boom', type: MediaType.photo),
            ],
            onProgress: (_) {},
            cancel: ColorEncodeCancel(),
          );
        } on Object catch (e) {
          error = e;
        }
      },
      encoder: _FakeEncoder([_Outcome.ok]),
      throwsFor: 'boom',
    );
    expect(error, isA<StateError>());
    expect(await exists(tester, first), isFalse);
  });

  group('namedForShareBytes', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]);
    final heic = Uint8List.fromList([0, 0, 0, 0x18, 0x66, 0x74]);
    MediaItem photo(MediaSourceType source) => MediaItem(
      id: 'p1',
      mediaType: MediaType.photo,
      sourceType: source,
      originalFilename: 'IMG_1.HEIC',
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    test("a photo service's preview standing in for a HEIC goes out as "
        'the JPEG it is', () {
      final named = namedForShareBytes(
        photo(MediaSourceType.serviceConnector),
        jpeg,
      );
      expect(
        (named.shareFilename, named.shareMimeType),
        ('IMG_1.jpg', 'image/jpeg'),
      );
    });

    test('a WebP preview (a server set to make them) goes out as a WebP', () {
      final webp = Uint8List.fromList([
        ...'RIFF'.codeUnits,
        0x24, 0, 0, 0, // chunk size
        ...'WEBPVP8 '.codeUnits,
      ]);

      final named = namedForShareBytes(
        photo(MediaSourceType.serviceConnector),
        webp,
      );

      expect(
        (named.shareFilename, named.shareMimeType),
        ('IMG_1.webp', 'image/webp'),
      );
    });

    test('an original, or another source, keeps its name', () {
      expect(
        namedForShareBytes(
          photo(MediaSourceType.serviceConnector),
          heic,
        ).shareFilename,
        'IMG_1.HEIC',
      );
      expect(
        namedForShareBytes(
          photo(MediaSourceType.localFile),
          jpeg,
        ).shareFilename,
        'IMG_1.HEIC',
      );
    });
  });

  group("a photo service's original this platform cannot read (a RAW)", () {
    final raw = Uint8List.fromList('not an image the codecs read'.codeUnits);
    // A 1 x 1 PNG.
    final rendition = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    MediaItem dng({ColorAdjustment? adjustment}) => _item(
      'p1',
      type: MediaType.photo,
      adjustment: adjustment,
      source: MediaSourceType.serviceConnector,
    ).copyWith(originalFilename: 'p1.dng');

    testWidgets('with a correction goes out as its corrected rendition', (
      tester,
    ) async {
      final files = await withRef(
        tester,
        (ref) => originalShareFiles(ref, [dng(adjustment: _warm)]),
        connectorOriginal: raw,
        connectorRendition: rendition,
      );
      expect(files.single.name, 'p1.jpg');
      expect(files.single.mimeType, 'image/jpeg');
      final bytes = (await tester.runAsync(files.single.readAsBytes))!;
      expect(bytes.take(2), [0xFF, 0xD8]);
    });

    testWidgets('without one goes out as it is', (tester) async {
      final files = await withRef(
        tester,
        (ref) => originalShareFiles(ref, [dng()]),
        connectorOriginal: raw,
        connectorRendition: rendition,
      );
      expect(files.single.name, 'p1.dng');
      expect(await tester.runAsync(files.single.readAsBytes), raw);
    });
  });

  testWidgets('originalShareFiles writes the original bytes', (tester) async {
    final files = await withRef(
      tester,
      (ref) => originalShareFiles(ref, [_item('v1', adjustment: _warm)]),
    );
    expect(files.single.name, 'v1.mov');
  });

  // A long clip is copied on disk, never read into memory (issue #3606).
  testWidgets('a linked video is copied from its file', (tester) async {
    final v1 = _item('v1', source: MediaSourceType.localFile);
    final clip = File(p.join(temp.path, 'clip.mov'))
      ..writeAsBytesSync([4, 5, 6]);
    final result = await withRef(
      tester,
      (ref) => prepareShareFiles(
        ref,
        [v1],
        onProgress: (_) {},
        cancel: ColorEncodeCancel(),
      ),
      noEncoder: true,
      pathFor: (_) => clip.path,
    );
    final shared = (result as ShareReady).files.single;
    expect(shared.path, p.join(temp.path, 'share', 'v1', 'v1.mov'));
    expect(File(shared.path).readAsBytesSync(), [4, 5, 6]);
    expect(clip.existsSync(), isTrue);
    // Deleted with the copies when the share goes no further.
    expect(result.correctedCopies.map((f) => f.path), [shared.path]);
  });

  testWidgets('Share original copies a linked video from its file', (
    tester,
  ) async {
    final v1 = _item(
      'v1',
      adjustment: _warm,
      source: MediaSourceType.localFile,
    );
    final clip = File(p.join(temp.path, 'clip.mov'))
      ..writeAsBytesSync([4, 5, 6]);
    final files = await withRef(
      tester,
      (ref) => originalShareFiles(ref, [v1]),
      pathFor: (_) => clip.path,
    );
    expect(File(files.single.path).readAsBytesSync(), [4, 5, 6]);
  });

  // A full disk, say: a retry from memory would fail the same way, after
  // holding the whole clip.
  testWidgets('a linked video that cannot be written to the share folder is '
      'reported, not read into memory', (tester) async {
    final v1 = _item('v1', source: MediaSourceType.localFile);
    final clip = File(p.join(temp.path, 'clip.mov'))
      ..writeAsBytesSync([4, 5, 6]);
    // Something that cannot be written over, where the copy goes.
    Directory(
      p.join(temp.path, 'share', 'v1', 'v1.mov', 'x'),
    ).createSync(recursive: true);
    final reads = <String>[];
    Object? error;
    await withRef(
      tester,
      (ref) async {
        try {
          await prepareShareFiles(
            ref,
            [v1],
            onProgress: (_) {},
            cancel: ColorEncodeCancel(),
          );
        } on Object catch (e) {
          error = e;
        }
        return true;
      },
      pathFor: (_) => clip.path,
      bytesReads: reads,
    );
    expect(error, isA<FileSystemException>());
    expect(reads, isEmpty);
    expect(clip.existsSync(), isTrue);
  });

  testWidgets('a linked video whose file is gone still falls back to its '
      'bytes', (tester) async {
    final reads = <String>[];
    final files = await withRef(
      tester,
      (ref) => originalShareFiles(ref, [
        _item('v1', source: MediaSourceType.localFile),
      ]),
      pathFor: (_) => p.join(temp.path, 'gone.mov'),
      bytesReads: reads,
    );
    expect(reads, ['v1']);
    expect(files.single.name, 'v1.mov');
  });

  testWidgets('a linked video with no path falls back to its bytes', (
    tester,
  ) async {
    final reads = <String>[];
    final files = await withRef(
      tester,
      (ref) => originalShareFiles(ref, [
        _item('v1', source: MediaSourceType.localFile),
      ]),
      pathFor: (_) => null,
      bytesReads: reads,
    );
    expect(reads, ['v1']);
    expect(files.single.name, 'v1.mov');
  });
}
