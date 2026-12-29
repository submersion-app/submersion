import 'dart:async';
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

/// A finished `ffprobe` or `ffmpeg -decoders`: its exit code and stdout.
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
/// [FfmpegMissingException] when the executable is not found. A [run] given
/// a `timeout` stops the process and throws [TimeoutException] when it has
/// not finished by then.
abstract interface class FfmpegLauncher {
  Future<FfmpegProcess> start(String executable, List<String> arguments);
  Future<FfmpegRunResult> run(
    String executable,
    List<String> arguments, {
    Duration? timeout,
  });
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
  Future<FfmpegRunResult> run(
    String executable,
    List<String> arguments, {
    Duration? timeout,
  }) async {
    final Process process;
    try {
      process = await Process.start(executable, arguments);
    } on ProcessException {
      throw const FfmpegMissingException();
    }
    // Nothing is sent: a run that waited on its input would never finish.
    unawaited(process.stdin.close());
    // Both streams are read to the end, stderr only so the process never
    // blocks on a full pipe; neither is decoded strictly, since a file's
    // name or tags need not be UTF-8.
    const text = Utf8Decoder(allowMalformed: true);
    final finished = Future.wait([
      process.stdout.transform(text).join(),
      process.stderr.drain<void>(),
      process.exitCode,
    ]);
    try {
      final done = await (timeout == null
          ? finished
          : finished.timeout(timeout));
      return FfmpegRunResult(
        exitCode: done[2] as int,
        stdout: done[0] as String,
      );
    } on TimeoutException {
      // Only this process: dart:io cannot stop a process group, so a hung
      // child started by a wrapper script on PATH is left running.
      process.kill(ProcessSignal.sigkill);
      rethrow;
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
