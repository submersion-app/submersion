import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';

/// A process that plays back [stdoutChunks] and [stderrLines], then exits
/// with [exit].
class FakeFfmpegProcess implements FfmpegProcess {
  FakeFfmpegProcess({
    this.stdoutChunks = const [],
    this.stderrOutput = const [],
    this.exit = 0,
    this.openEnded = false,
  });

  /// Streams that never end on their own, as a decoder still running.
  final bool openEnded;
  final _stdoutOpen = StreamController<List<int>>();
  final _stderrOpen = StreamController<String>();

  final List<List<int>> stdoutChunks;
  final List<String> stderrOutput;
  final int exit;
  var killed = false;

  @override
  Stream<List<int>> get stdout =>
      openEnded ? _stdoutOpen.stream : Stream.fromIterable(stdoutChunks);

  @override
  Stream<String> get stderrLines =>
      openEnded ? _stderrOpen.stream : Stream.fromIterable(stderrOutput);

  @override
  Future<int> get exitCode async => exit;

  @override
  void kill() => killed = true;
}

/// A launcher that hands out [processes] in order and answers [run] from
/// [runs], keyed by executable.
class FakeFfmpegLauncher implements FfmpegLauncher {
  FakeFfmpegLauncher({
    List<FakeFfmpegProcess> processes = const [],
    this.runs = const {},
    this.hanging = const {},
  }) : _processes = [...processes];

  final List<FakeFfmpegProcess> _processes;
  final Map<String, FfmpegRunResult> runs;

  /// Executables whose run never answers until its timeout.
  final Set<String> hanging;

  /// Every run, as its executable followed by its arguments.
  final ran = <List<String>>[];

  /// The timeout each run was given, in order.
  final timeouts = <Duration?>[];

  /// Every start, as its executable followed by its arguments.
  final starts = <List<String>>[];
  final started = <FakeFfmpegProcess>[];

  @override
  Future<FfmpegProcess> start(String executable, List<String> arguments) async {
    starts.add([executable, ...arguments]);
    // With nothing left to hand out, ffmpeg is not installed.
    if (_processes.isEmpty) throw const FfmpegMissingException();
    final process = _processes.removeAt(0);
    started.add(process);
    return process;
  }

  @override
  Future<FfmpegRunResult> run(
    String executable,
    List<String> arguments, {
    Duration? timeout,
  }) async {
    ran.add([executable, ...arguments]);
    timeouts.add(timeout);
    if (hanging.contains(executable)) {
      // Never answers; stopped at the timeout, as the real launcher does.
      final never = Completer<FfmpegRunResult>().future;
      return timeout == null ? never : never.timeout(timeout);
    }
    final result = runs[executable];
    if (result == null) throw const FfmpegMissingException();
    return result;
  }
}

/// ffprobe's JSON for one video stream.
String probeJson({
  int width = 1920,
  int height = 1080,
  String? duration = '12.5',
  String startTime = '0.000000',
  int? sideDataRotation,
  String? rotateTag,
  String? streamDuration,
}) => jsonEncode({
  'streams': [
    {
      'width': width,
      'height': height,
      if (sideDataRotation != null)
        'side_data_list': [
          {'rotation': sideDataRotation},
        ],
      if (rotateTag != null) 'tags': {'rotate': rotateTag},
      'duration': ?streamDuration,
    },
  ],
  'format': {'duration': ?duration, 'start_time': startTime},
});

/// What ffmpeg's showinfo filter logs for a frame shown at [seconds].
String showinfo(int n, double seconds) =>
    '[Parsed_showinfo_1 @ 0x6000] n:${n.toString().padLeft(4)} '
    'pts:${(seconds * 90000).round().toString().padLeft(7)} '
    'pts_time:$seconds duration:3000 pos:1234 fmt:rgba';

/// [count] frames of [width] x [height] RGBA, each filled with its index.
List<List<int>> rgbaFrames(int count, {int width = 2, int height = 2}) => [
  for (var i = 0; i < count; i++)
    Uint8List(width * height * 4)..fillRange(0, width * height * 4, i),
];
