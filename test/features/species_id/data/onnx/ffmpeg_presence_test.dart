import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_presence.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';

import 'ffmpeg_test_fakes.dart';

const _ok = FfmpegRunResult(exitCode: 0, stdout: 'ffmpeg version 7.1');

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
    expect(launcher.timeouts, [
      const Duration(seconds: 3),
      const Duration(seconds: 3),
    ]);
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

  test('ffmpeg removed since the last look turns scanning off', () async {
    linuxFfmpegFound = true;
    final changed = await refreshLinuxFfmpeg(launcher: FakeFfmpegLauncher());
    expect(changed, isTrue);
    expect(linuxFfmpegFound, isFalse);
  });
}
