import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_presence.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';

import 'ffmpeg_test_fakes.dart';

const _ok = FfmpegRunResult(exitCode: 0, stdout: 'ffmpeg version 7.1');

/// A line of `ffmpeg -decoders` per name in [names], under its real header.
FfmpegRunResult _decoders(List<String> names) => FfmpegRunResult(
  exitCode: 0,
  stdout: [
    'Decoders:',
    ' V..... = Video',
    ' ------',
    for (final name in names) ' VFS..D $name    $name (codec h264)',
  ].join('\n'),
);

void main() {
  setUp(() => addTearDown(resetLinuxFfmpegFound));

  test('finding ffmpeg and ffprobe turns video scanning on', () async {
    final changed = await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(runs: {'ffmpeg': _ok, 'ffprobe': _ok}),
    );
    expect(changed, isTrue);
    expect(linuxFfmpegFound, isTrue);
  });

  test('ffmpeg without ffprobe is not enough', () async {
    final changed = await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(runs: {'ffmpeg': _ok}),
    );
    expect(changed, isFalse);
    expect(linuxFfmpegFound, isFalse);
  });

  test('an ffmpeg that fails to run is not found', () async {
    await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(
        runs: {
          'ffmpeg': const FfmpegRunResult(exitCode: 127, stdout: ''),
          'ffprobe': _ok,
        },
      ),
    );
    expect(linuxFfmpegFound, isFalse);
  });

  test('an ffmpeg that never answers counts as not found', () async {
    final changed = await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(
        runs: {'ffmpeg': _ok, 'ffprobe': _ok},
        hanging: {'ffmpeg'},
      ),
      timeout: const Duration(milliseconds: 20),
    );
    expect(changed, isFalse);
    expect(linuxFfmpegFound, isFalse);
  });

  test('hands the launcher the timeout, so it can stop a hung run', () async {
    final launcher = FakeFfmpegLauncher(runs: {'ffmpeg': _ok, 'ffprobe': _ok});
    await refreshLinuxFfmpeg(
      launcher: launcher,
      timeout: const Duration(seconds: 3),
    );
    expect(launcher.timeouts, List.filled(3, const Duration(seconds: 3)));
  });

  test('a real run past its timeout is stopped', () async {
    final watch = Stopwatch()..start();
    await expectLater(
      const SystemFfmpegLauncher().run('sleep', const [
        '5',
      ], timeout: const Duration(milliseconds: 200)),
      throwsA(isA<TimeoutException>()),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('a second look with the same answer reports no change', () async {
    final launcher = FakeFfmpegLauncher(runs: {'ffmpeg': _ok, 'ffprobe': _ok});
    await refreshLinuxFfmpeg(launcher: launcher);
    expect(await refreshLinuxFfmpeg(launcher: launcher), isFalse);
    expect(linuxFfmpegFound, isTrue);
  });

  test('an ffmpeg with the camera decoders is not limited', () async {
    await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(
        runs: {
          'ffmpeg': _decoders(['av1', 'h264', 'hevc']),
          'ffprobe': _ok,
        },
      ),
    );
    expect(linuxFfmpegFound, isTrue);
    expect(linuxFfmpegLimited, isFalse);
  });

  test('an ffmpeg without them still scans, but is limited', () async {
    // Fedora's ffmpeg-free: AV1 and the like, H.264 only through OpenH264.
    final changed = await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(
        runs: {
          'ffmpeg': _decoders(['av1', 'libopenh264', 'vp9']),
          'ffprobe': _ok,
        },
      ),
    );
    expect(changed, isTrue);
    expect(linuxFfmpegFound, isTrue);
    expect(linuxFfmpegLimited, isTrue);
  });

  test('one of the two decoders is not enough', () async {
    await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(
        runs: {
          'ffmpeg': _decoders(['h264']),
          'ffprobe': _ok,
        },
      ),
    );
    expect(linuxFfmpegLimited, isTrue);
  });

  test('swapping a limited ffmpeg for the full one is a change', () async {
    linuxFfmpegFound = true;
    linuxFfmpegLimited = true;
    final changed = await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(
        runs: {
          'ffmpeg': _decoders(['h264', 'hevc']),
          'ffprobe': _ok,
        },
      ),
    );
    expect(changed, isTrue);
    expect(linuxFfmpegLimited, isFalse);
  });

  test('an ffmpeg with x264 writes videos', () async {
    final changed = await refreshLinuxFfmpeg(
      launcher: FakeFfmpegLauncher(
        runs: {
          'ffmpeg': _decoders(['h264', 'hevc', 'libx264']),
          'ffprobe': _ok,
        },
      ),
    );
    expect(changed, isTrue);
    expect(linuxFfmpegEncodes, isTrue);
  });

  test('gaining or losing x264 alone is a change', () async {
    FakeFfmpegLauncher withCodecs(List<String> names) =>
        FakeFfmpegLauncher(runs: {'ffmpeg': _decoders(names), 'ffprobe': _ok});
    // Fedora's ffmpeg-free writes H.264 through OpenH264 at best.
    await refreshLinuxFfmpeg(
      launcher: withCodecs(['h264', 'hevc', 'libopenh264']),
    );
    expect(linuxFfmpegEncodes, isFalse);
    expect(
      await refreshLinuxFfmpeg(
        launcher: withCodecs(['h264', 'hevc', 'libx264']),
      ),
      isTrue,
    );
    expect(
      await refreshLinuxFfmpeg(launcher: withCodecs(['h264', 'hevc'])),
      isTrue,
    );
    expect(linuxFfmpegEncodes, isFalse);
  });

  test('ffmpeg removed since the last look writes no videos', () async {
    linuxFfmpegEncodes = true;
    await refreshLinuxFfmpeg(launcher: FakeFfmpegLauncher());
    expect(linuxFfmpegEncodes, isFalse);
  });

  test('a missing ffmpeg is not a limited one', () async {
    linuxFfmpegLimited = true;
    await refreshLinuxFfmpeg(launcher: FakeFfmpegLauncher());
    expect(linuxFfmpegLimited, isFalse);
  });

  test('ffmpeg removed since the last look turns scanning off', () async {
    linuxFfmpegFound = true;
    final changed = await refreshLinuxFfmpeg(launcher: FakeFfmpegLauncher());
    expect(changed, isTrue);
    expect(linuxFfmpegFound, isFalse);
  });
}
