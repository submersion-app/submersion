import 'dart:convert';
import 'dart:io';

/// A running `ffmpeg` (issue #5195): its raw stdout, its stderr as lines,
/// and how it ended.
abstract interface class FfmpegProcess {
  Stream<List<int>> get stdout;
  Stream<String> get stderrLines;
  Future<int> get exitCode;
  void kill();
}

/// A finished `ffprobe` or `ffmpeg -version`: its exit code and stdout.
class FfmpegRunResult {
  const FfmpegRunResult({required this.exitCode, required this.stdout});

  final int exitCode;
  final String stdout;
}

/// The executable asked for is not installed (not on PATH).
class FfmpegMissingException implements Exception {
  const FfmpegMissingException();

  @override
  String toString() => 'FfmpegMissingException: not on PATH';
}

/// Starts and runs `ffmpeg` and `ffprobe`; a seam, so the Linux frame
/// reader is tested without either installed. Both throw
/// [FfmpegMissingException] when the executable is not found.
abstract interface class FfmpegLauncher {
  Future<FfmpegProcess> start(String executable, List<String> arguments);
  Future<FfmpegRunResult> run(String executable, List<String> arguments);
}

/// [FfmpegLauncher] over `dart:io`'s [Process].
class SystemFfmpegLauncher implements FfmpegLauncher {
  const SystemFfmpegLauncher();

  @override
  Future<FfmpegProcess> start(String executable, List<String> arguments) async {
    try {
      return _SystemFfmpegProcess(await Process.start(executable, arguments));
    } on ProcessException {
      throw const FfmpegMissingException();
    }
  }

  @override
  Future<FfmpegRunResult> run(String executable, List<String> arguments) async {
    try {
      final result = await Process.run(
        executable,
        arguments,
        stdoutEncoding: const Utf8Codec(allowMalformed: true),
      );
      return FfmpegRunResult(
        exitCode: result.exitCode,
        stdout: result.stdout as String,
      );
    } on ProcessException {
      throw const FfmpegMissingException();
    }
  }
}

class _SystemFfmpegProcess implements FfmpegProcess {
  _SystemFfmpegProcess(this._process);

  final Process _process;

  @override
  Stream<List<int>> get stdout => _process.stdout;

  @override
  Stream<String> get stderrLines => _process.stderr
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  void kill() => _process.kill();
}
