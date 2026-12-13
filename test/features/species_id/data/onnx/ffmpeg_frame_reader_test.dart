import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_frame_reader.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';

import 'ffmpeg_test_fakes.dart';

Matcher _fails(String code) =>
    throwsA(isA<VisionEngineException>().having((e) => e.code, 'code', code));

void main() {
  FakeFfmpegLauncher launcher({
    String? probe,
    int probeExit = 0,
    List<FakeFfmpegProcess> processes = const [],
  }) => FakeFfmpegLauncher(
    processes: processes,
    runs: {
      'ffprobe': FfmpegRunResult(
        exitCode: probeExit,
        stdout: probe ?? probeJson(width: 2, height: 2),
      ),
    },
  );

  /// A decoder process giving 2x2 frames shown at [seconds].
  FakeFfmpegProcess decoder(List<double> seconds) => FakeFfmpegProcess(
    stdoutChunks: rgbaFrames(seconds.length),
    stderrOutput: [
      'Input #0, mov,mp4,m4a,3gp,3g2,mj2, from \'/videos/a.mp4\':',
      for (var i = 0; i < seconds.length; i++) showinfo(i, seconds[i]),
    ],
  );

  group('open', () {
    test('reports the probed size and duration', () async {
      final reader = FfmpegFrameReader(launcher: launcher(probe: probeJson()));
      final video = await reader.open('/videos/a.mp4');
      expect(video, (handle: 1, width: 1920, height: 1080, durationMs: 12500));
    });

    test('swaps the size of a video rotated 90 degrees', () async {
      final bySideData = FfmpegFrameReader(
        launcher: launcher(probe: probeJson(sideDataRotation: -90)),
      );
      final a = await bySideData.open('/videos/a.mp4');
      expect((a.width, a.height), (1080, 1920));

      final byTag = FfmpegFrameReader(
        launcher: launcher(probe: probeJson(rotateTag: '270')),
      );
      final b = await byTag.open('/videos/a.mp4');
      expect((b.width, b.height), (1080, 1920));
    });

    test('keeps the size of a video turned upside down', () async {
      final reader = FfmpegFrameReader(
        launcher: launcher(probe: probeJson(sideDataRotation: 180)),
      );
      final video = await reader.open('/videos/a.mp4');
      expect((video.width, video.height), (1920, 1080));
    });

    test('takes the stream duration when the container gives none', () async {
      final reader = FfmpegFrameReader(
        launcher: launcher(
          probe: probeJson(duration: null, streamDuration: '8.25'),
        ),
      );
      final video = await reader.open('/videos/a.mp4');
      expect(video.durationMs, 8250);
    });

    test(
      'reads the first real video stream, not an attached picture',
      () async {
        final fake = launcher(
          processes: [
            decoder([0]),
          ],
        );
        final reader = FfmpegFrameReader(launcher: fake);
        final video = await reader.open('/videos/a.mp4');
        await reader.next(video.handle, atOrAfterMs: 0, maxSide: 640);
        expect(fake.ran.single, containsAllInOrder(['-select_streams', 'V:0']));
        expect(fake.starts.single, containsAllInOrder(['-map', '0:V:0']));
      },
    );

    test('fails as decode_failed when ffprobe fails', () async {
      final reader = FfmpegFrameReader(launcher: launcher(probeExit: 1));
      await expectLater(reader.open('/videos/a.mp4'), _fails('decode_failed'));
    });

    test('fails as decode_failed for a file with no video stream', () async {
      final reader = FfmpegFrameReader(
        launcher: launcher(probe: '{"streams":[],"format":{}}'),
      );
      await expectLater(reader.open('/videos/a.mp4'), _fails('decode_failed'));
    });

    test('fails as decode_failed when ffprobe prints no JSON', () async {
      for (final probe in ['not json', '[]', '{"streams":[{"width":0}]}']) {
        final reader = FfmpegFrameReader(launcher: launcher(probe: probe));
        await expectLater(
          reader.open('/videos/a.mp4'),
          _fails('decode_failed'),
          reason: probe,
        );
      }
    });

    test('fails as decode_failed when ffprobe stalls', () async {
      final reader = FfmpegFrameReader(
        launcher: FakeFfmpegLauncher(hanging: {'ffprobe'}),
        probeTimeout: const Duration(milliseconds: 20),
      );
      await expectLater(reader.open('/videos/a.mp4'), _fails('decode_failed'));
    });

    test('fails as unsupported when ffprobe is not installed', () async {
      final reader = FfmpegFrameReader(launcher: FakeFfmpegLauncher());
      await expectLater(reader.open('/videos/a.mp4'), _fails('unsupported'));
    });
  });

  group('next', () {
    test('returns the first frame at or after the time asked, with its own '
        'time', () async {
      final fake = launcher(
        processes: [
          decoder([0, 0.033, 0.066]),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      final frame = await reader.next(
        video.handle,
        atOrAfterMs: 40,
        maxSide: 640,
      );
      expect(frame!.ms, 66);
      expect(frame.image.width, 2);
      expect(frame.image.height, 2);
      expect(frame.image.bytes, everyElement(2));
    });

    test(
      'reports times from the start of the video, not of the file',
      () async {
        final fake = launcher(
          probe: probeJson(width: 2, height: 2, startTime: '1.000000'),
          processes: [
            decoder([1.0, 1.5]),
          ],
        );
        final reader = FfmpegFrameReader(launcher: fake);
        final video = await reader.open('/videos/a.mp4');
        final frame = await reader.next(
          video.handle,
          atOrAfterMs: 400,
          maxSide: 640,
        );
        expect(frame!.ms, 500);
      },
    );

    test('carries on from the running decoder for a later time', () async {
      final fake = launcher(
        processes: [
          decoder([0, 0.25, 0.5]),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      expect(
        (await reader.next(video.handle, atOrAfterMs: 0, maxSide: 640))!.ms,
        0,
      );
      expect(
        (await reader.next(video.handle, atOrAfterMs: 400, maxSide: 640))!.ms,
        500,
      );
      expect(fake.starts, hasLength(1));
    });

    test(
      'fails as decode_failed when ffmpeg fails after some frames',
      () async {
        final fake = launcher(
          processes: [
            FakeFfmpegProcess(
              stdoutChunks: rgbaFrames(1),
              stderrOutput: [
                showinfo(0, 0),
                'Error while decoding stream #0:0',
              ],
              exit: 1,
            ),
          ],
        );
        final reader = FfmpegFrameReader(launcher: fake);
        final video = await reader.open('/videos/a.mp4');
        await reader.next(video.handle, atOrAfterMs: 0, maxSide: 640);
        await expectLater(
          reader.next(video.handle, atOrAfterMs: 100, maxSide: 640),
          _fails('decode_failed'),
        );
      },
    );

    test('returns null at the end of the video', () async {
      final fake = launcher(
        processes: [
          decoder([0]),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      await reader.next(video.handle, atOrAfterMs: 0, maxSide: 640);
      expect(
        await reader.next(video.handle, atOrAfterMs: 100, maxSide: 640),
        isNull,
      );
    });

    test('restarts the decoder for an earlier time', () async {
      final fake = launcher(
        processes: [
          decoder([1.0]),
          decoder([0]),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      expect(
        (await reader.next(video.handle, atOrAfterMs: 1000, maxSide: 640))!.ms,
        1000,
      );
      final again = await reader.next(
        video.handle,
        atOrAfterMs: 0,
        maxSide: 640,
      );
      expect(again!.ms, 0);
      expect(fake.starts, hasLength(2));
      expect(fake.started.first.killed, isTrue);
    });

    test('restarts the decoder for a time far ahead', () async {
      final fake = launcher(
        processes: [
          decoder([0, 0.25]),
          decoder([60.0]),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      await reader.next(video.handle, atOrAfterMs: 0, maxSide: 640);
      final far = await reader.next(
        video.handle,
        atOrAfterMs: 60000,
        maxSide: 640,
      );
      expect(far!.ms, 60000);
      expect(fake.starts, hasLength(2));
      expect(fake.starts.last, containsAllInOrder(['-ss', '60.000']));
    });

    test('fails as decode_failed when ffmpeg gives no frame times', () async {
      final fake = launcher(
        processes: [
          FakeFfmpegProcess(
            stdoutChunks: rgbaFrames(40),
            stderrOutput: ['Stream #0:0: Video: h264'],
          ),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      await expectLater(
        reader.next(video.handle, atOrAfterMs: 0, maxSide: 640),
        _fails('decode_failed'),
      );
    });

    test('a read still waiting ends when the video is closed', () async {
      final running = FakeFfmpegProcess(openEnded: true);
      final reader = FfmpegFrameReader(
        launcher: launcher(processes: [running]),
      );
      final video = await reader.open('/videos/a.mp4');
      final pending = reader.next(video.handle, atOrAfterMs: 0, maxSide: 640);
      await Future<void>.delayed(Duration.zero);
      await reader.close(video.handle);
      expect(await pending.timeout(const Duration(seconds: 2)), isNull);
      expect(running.killed, isTrue);
    });

    test('fails as decode_failed when ffmpeg goes quiet', () async {
      final stalled = FakeFfmpegProcess(openEnded: true);
      final reader = FfmpegFrameReader(
        launcher: launcher(processes: [stalled]),
        stallTimeout: const Duration(milliseconds: 20),
      );
      final video = await reader.open('/videos/a.mp4');
      await expectLater(
        reader.next(video.handle, atOrAfterMs: 0, maxSide: 640),
        _fails('decode_failed'),
      );
    });

    test('fails as decode_failed on a short frame', () async {
      final fake = launcher(
        processes: [
          FakeFfmpegProcess(
            stdoutChunks: [List.filled(10, 0)],
            stderrOutput: [showinfo(0, 0)],
          ),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      await expectLater(
        reader.next(video.handle, atOrAfterMs: 0, maxSide: 640),
        _fails('decode_failed'),
      );
    });

    test('scales so the longer side is at most maxSide', () async {
      final fake = launcher(
        probe: probeJson(width: 4000, height: 2000),
        processes: [
          FakeFfmpegProcess(
            stdoutChunks: rgbaFrames(1, width: 1000, height: 500),
            stderrOutput: [showinfo(0, 0)],
          ),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      final frame = await reader.next(
        video.handle,
        atOrAfterMs: 0,
        maxSide: 1000,
      );
      expect((frame!.image.width, frame.image.height), (1000, 500));
      expect(fake.starts.single.join(' '), contains('scale=1000:500'));
    });

    test('never scales a small video up', () async {
      final fake = launcher(
        probe: probeJson(width: 640, height: 360),
        processes: [
          FakeFfmpegProcess(
            stdoutChunks: rgbaFrames(1, width: 640, height: 360),
            stderrOutput: [showinfo(0, 0)],
          ),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      final frame = await reader.next(
        video.handle,
        atOrAfterMs: 0,
        maxSide: 1280,
      );
      expect((frame!.image.width, frame.image.height), (640, 360));
    });

    test('fails as decode_failed for a video that is not open', () async {
      final reader = FfmpegFrameReader(launcher: launcher());
      await expectLater(
        reader.next(7, atOrAfterMs: 0, maxSide: 640),
        _fails('decode_failed'),
      );
    });
  });

  group('frameAt', () {
    test('returns one frame from an exact seek', () async {
      final fake = launcher(
        processes: [FakeFfmpegProcess(stdoutChunks: rgbaFrames(1))],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      final image = await reader.frameAt(video.handle, 2500, maxSide: 640);
      expect((image!.width, image.height), (2, 2));
      expect(fake.starts.single, containsAllInOrder(['-ss', '2.500']));
      expect(fake.starts.single, containsAllInOrder(['-frames:v', '1']));
    });

    test(
      'fails as decode_failed when the frame read stalls, and stops it',
      () async {
        final stalled = FakeFfmpegProcess(openEnded: true);
        final reader = FfmpegFrameReader(
          launcher: launcher(processes: [stalled]),
          frameTimeout: const Duration(milliseconds: 20),
        );
        final video = await reader.open('/videos/a.mp4');
        await expectLater(
          reader.frameAt(video.handle, 2500, maxSide: 640),
          _fails('decode_failed'),
        );
        expect(stalled.killed, isTrue);
      },
    );

    test('fails as decode_failed on a frame of the wrong size', () async {
      final fake = launcher(
        processes: [
          FakeFfmpegProcess(stdoutChunks: [List.filled(10, 0)]),
        ],
      );
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      await expectLater(
        reader.frameAt(video.handle, 2500, maxSide: 640),
        _fails('decode_failed'),
      );
    });

    test('fails as unsupported when ffmpeg is not installed', () async {
      final reader = FfmpegFrameReader(launcher: launcher());
      final video = await reader.open('/videos/a.mp4');
      await expectLater(
        reader.frameAt(video.handle, 0, maxSide: 640),
        _fails('unsupported'),
      );
    });

    test('returns null when no frame comes', () async {
      final fake = launcher(processes: [FakeFfmpegProcess(exit: 1)]);
      final reader = FfmpegFrameReader(launcher: fake);
      final video = await reader.open('/videos/a.mp4');
      expect(await reader.frameAt(video.handle, 2500, maxSide: 640), isNull);
    });
  });

  test('close kills the running decoder', () async {
    final fake = launcher(
      processes: [
        decoder([0, 0.25]),
      ],
    );
    final reader = FfmpegFrameReader(launcher: fake);
    final video = await reader.open('/videos/a.mp4');
    await reader.next(video.handle, atOrAfterMs: 0, maxSide: 640);
    await reader.close(video.handle);
    expect(fake.started.single.killed, isTrue);
    await reader.close(99);
  });

  test('a PC reports neither heat nor low memory', () async {
    final state = await FfmpegFrameReader(launcher: launcher()).deviceState();
    expect(state.thermalSevere, isFalse);
    expect(state.lowMemory, isFalse);
  });
}
