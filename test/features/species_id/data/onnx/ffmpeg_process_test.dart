import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';

/// [SystemFfmpegLauncher] over real processes: `sh` stands in for ffmpeg,
/// since it is on every machine the suite runs on.
void main() {
  const launcher = SystemFfmpegLauncher();
  const missing = 'submersion-no-such-ffmpeg';

  test('run gives the exit code and the stdout', () async {
    final result = await launcher.run('sh', const [
      '-c',
      'printf "ffmpeg version 7.1"; printf "noise" >&2; exit 3',
    ]);
    expect(result.exitCode, 3);
    expect(result.stdout, 'ffmpeg version 7.1');
  });

  test('run reads output that is not UTF-8 without failing', () async {
    final result = await launcher.run('sh', const [
      '-c',
      r'printf "caf\351"; printf "caf\351" >&2',
    ]);
    expect(result.exitCode, 0);
    expect(result.stdout, startsWith('caf'));
  });

  test('run of a missing executable says it is missing', () async {
    await expectLater(
      launcher.run(missing, const ['-version']),
      throwsA(isA<FfmpegMissingException>()),
    );
  });

  test('start of a missing executable says it is missing', () async {
    await expectLater(
      launcher.start(missing, const []),
      throwsA(isA<FfmpegMissingException>()),
    );
  });

  test('start streams raw stdout and stderr as lines', () async {
    final process = await launcher.start('sh', const [
      '-c',
      'printf "abc"; printf "one\\ntwo\\n" >&2',
    ]);
    final out = <int>[];
    final lines = <String>[];
    await Future.wait([
      process.stdout.forEach(out.addAll),
      process.stderrLines.forEach(lines.add),
    ]);
    expect(await process.exitCode, 0);
    expect(utf8.decode(out), 'abc');
    expect(lines, ['one', 'two']);
  });

  test('kill ends a running process', () async {
    final process = await launcher.start('sh', const ['-c', 'sleep 5']);
    process.kill();
    final code = await process.exitCode.timeout(const Duration(seconds: 3));
    expect(code, isNot(0));
  });

  test('the missing-executable error names itself', () {
    expect(const FfmpegMissingException().toString(), contains('not on PATH'));
  });
}
