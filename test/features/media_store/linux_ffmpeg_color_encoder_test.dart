import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'mp4_recording_info_test.dart' show movie, mvhd;

const _identity = <double>[
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// Answers ffprobe with one H.264 clip, ten seconds from 1 s in, and
/// `ffmpeg -encoders` with [encoders].
class _Tools implements TranscoderProcessRunner {
  _Tools({
    this.encoders = const ['libx264', 'libx265'],
    this.probeExit = 0,
    this.audio,
    this.beforeProbe,
  });

  final List<String> encoders;
  final int probeExit;
  final String? audio;
  final Future<void>? beforeProbe;

  @override
  Future<ProcessRunResult> run(String executable, List<String> args) async {
    if (executable == 'ffmpeg') {
      return ProcessRunResult(
        exitCode: 0,
        stdout: [for (final e in encoders) ' V..... $e  an encoder'].join('\n'),
        stderr: '',
      );
    }
    await beforeProbe;
    return ProcessRunResult(
      exitCode: probeExit,
      stdout: jsonEncode({
        'streams': [
          {
            'index': 0,
            'codec_type': 'video',
            'codec_name': 'h264',
            'width': 64,
            'height': 48,
            'pix_fmt': 'yuv420p',
            'start_time': '1.0',
            'duration': '10.0',
          },
          if (audio != null)
            {'index': 1, 'codec_type': 'audio', 'codec_name': audio},
        ],
      }),
      stderr: 'broken file',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A standard input that takes [accepts] pictures, then breaks like the
/// pipe of an ffmpeg that has gone.
class _Pipe implements IOSink {
  _Pipe({this.accepts = 1 << 30});

  final int accepts;
  var taken = 0;
  var closed = false;

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final _ in stream) {
      if (taken == accepts) {
        throw const SocketException('Broken pipe');
      }
      taken++;
    }
  }

  @override
  Future<void> close() async => closed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ffmpeg implements Process {
  _Ffmpeg({_Pipe? stdin}) : stdin = stdin ?? _Pipe();

  final out = StreamController<List<int>>();
  final err = StreamController<List<int>>();
  final _exit = Completer<int>();
  ProcessSignal? killedWith;

  void end(int code) {
    if (_exit.isCompleted) return;
    unawaited(out.close());
    unawaited(err.close());
    _exit.complete(code);
  }

  @override
  final _Pipe stdin;
  @override
  Stream<List<int>> get stdout => out.stream;
  @override
  Stream<List<int>> get stderr => err.stream;
  @override
  Future<int> get exitCode => _exit.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killedWith = signal;
    end(-9);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The colour encoder on Linux, on a stand-in for ffmpeg (issue #3606).
void main() {
  late Directory dir;
  late File source;
  late File output;
  late List<String> arguments;
  String? folder;
  final made = DateTime.utc(2026, 5, 1, 10);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('linux_encoder');
    addTearDown(() => dir.delete(recursive: true));
    source = File(p.join(dir.path, 'in.mp4'))
      ..writeAsBytesSync(movie([mvhd(made)]));
    output = File(p.join(dir.path, 'out.mp4'));
    folder = null;
  });

  /// Encodes with [ffmpeg] standing in, which [act] drives once started.
  Future<void> encode({
    _Tools? tools,
    _Ffmpeg? ffmpeg,
    required void Function(_Ffmpeg ffmpeg, File tmp) act,
    ColorEncodeCancel? cancel,
    void Function(double)? onProgress,
    OverlayTimeline? overlay,
  }) =>
      LinuxFfmpegColorEncoder(
        runner: tools ?? _Tools(),
        start: (executable, args, {workingDirectory}) async {
          expect(executable, 'ffmpeg');
          arguments = args;
          folder = workingDirectory;
          final process = ffmpeg ?? _Ffmpeg();
          act(process, File(args.last));
          return process;
        },
      ).encodeWithColor(
        source: source,
        output: output,
        timeline: ColorTimeline([
          ColorTimelineKey(timeMs: 0, matrix: _identity),
        ]),
        cancel: cancel,
        onProgress: onProgress,
        overlay: overlay,
      );

  void finish(_Ffmpeg ffmpeg, File tmp) {
    tmp.writeAsBytesSync(movie([mvhd(DateTime.utc(2030))]));
    ffmpeg.end(0);
  }

  OverlayTimeline overlayFrom(String path) => OverlayTimeline(
    sprites: [OverlaySprite(id: 1, path: path, width: 8, height: 8)],
    placements: [
      OverlayPlacement(
        spriteId: 1,
        startMs: 0,
        endMs: 11000,
        keys: const [OverlayKeyframe(0, OverlayRect(0, 0, 8, 8))],
      ),
    ],
  );

  String spritePath() {
    final file = File(p.join(dir.path, 's.png'))
      ..writeAsBytesSync(img.encodePng(img.Image(width: 8, height: 8)));
    return file.path;
  }

  /// Nothing half-written, and no working folder, is left.
  void expectClean() {
    expect(File('${output.path}.tmp').existsSync(), isFalse);
    if (folder != null) expect(Directory(folder!).existsSync(), isFalse);
  }

  test('writes the copy, dated as the source', () async {
    await encode(act: finish);
    expect((await readMp4RecordingInfo(output)).created, made);
    expect(arguments, contains(source.absolute.path));
    expectClean();
  });

  test('progress follows the clip from its own start, and ends at 1', () async {
    final seen = <double>[];
    await encode(
      onProgress: seen.add,
      act: (ffmpeg, tmp) {
        ffmpeg.out.add(
          utf8.encode(
            'out_time_us=N/A\nout_time_us=6000000\nout_time_us=3500000\n'
            'out_time_us=11000000\nprogress=end\n',
          ),
        );
        finish(ffmpeg, tmp);
      },
    );
    expect(seen, [0, 0.5, 0.99, 1.0]);
  });

  test('a cancel stops ffmpeg at once and leaves nothing', () async {
    final cancel = ColorEncodeCancel();
    final ffmpeg = _Ffmpeg();
    await expectLater(
      encode(
        cancel: cancel,
        ffmpeg: ffmpeg,
        act: (_, tmp) {
          tmp.writeAsBytesSync([1]);
          cancel.cancel();
        },
      ),
      throwsA(isA<TranscodeCancelledException>()),
    );
    expect(ffmpeg.killedWith, ProcessSignal.sigkill);
    expect(output.existsSync(), isFalse);
    expectClean();
  });

  test('a cancel does not wait for a slow probe', () async {
    final cancel = ColorEncodeCancel();
    final probe = Completer<void>();
    final encoding = encode(
      cancel: cancel,
      tools: _Tools(beforeProbe: probe.future),
      act: (_, _) => fail('ffmpeg was started'),
    );
    cancel.cancel();
    await expectLater(encoding, throwsA(isA<TranscodeCancelledException>()));
    probe.complete();
  });

  test('an ffmpeg without the encoder cannot do it', () async {
    await expectLater(
      encode(
        tools: _Tools(encoders: const ['libx265', 'h264_vaapi']),
        act: (_, _) => fail('ffmpeg was started'),
      ),
      throwsA(isA<TranscodeUnsupportedException>()),
    );
  });

  test('no ffprobe, or sound it cannot read, cannot be done', () async {
    for (final tools in [_Tools(probeExit: 127), _Tools(audio: 'none')]) {
      await expectLater(
        encode(tools: tools, act: (_, _) => fail('ffmpeg was started')),
        throwsA(isA<TranscodeUnsupportedException>()),
      );
    }
  });

  test('an unreadable clip fails with what ffprobe said', () async {
    await expectLater(
      encode(
        tools: _Tools(probeExit: 1),
        act: (_, _) => fail('ffmpeg was started'),
      ),
      throwsA(
        isA<TranscodeException>().having(
          (e) => e.message,
          'message',
          contains('broken file'),
        ),
      ),
    );
  });

  test('an ffmpeg that fails says why, and leaves nothing', () async {
    await expectLater(
      encode(
        act: (ffmpeg, tmp) {
          tmp.writeAsBytesSync([1]);
          ffmpeg.err.add(utf8.encode('No space left on device\n'));
          ffmpeg.end(1);
        },
      ),
      throwsA(
        isA<TranscodeException>().having(
          (e) => e.message,
          'message',
          contains('No space left'),
        ),
      ),
    );
    expect(output.existsSync(), isFalse);
    expectClean();
  });

  test('an ffmpeg that wrote nothing is a failure, not a crash', () async {
    await expectLater(
      encode(act: (ffmpeg, _) => ffmpeg.end(0)),
      throwsA(isA<TranscodeException>()),
    );
  });

  test("the overlay is fed to ffmpeg's standard input", () async {
    final ffmpeg = _Ffmpeg();
    await encode(
      ffmpeg: ffmpeg,
      overlay: overlayFrom(spritePath()),
      act: (_, tmp) =>
          Timer(const Duration(milliseconds: 300), () => finish(ffmpeg, tmp)),
    );
    expect(arguments, contains('pipe:0'));
    expect(ffmpeg.stdin.taken, greaterThan(10));
  });

  test('an ffmpeg done before the overlay ends is no failure', () async {
    final ffmpeg = _Ffmpeg(stdin: _Pipe(accepts: 3));
    await encode(
      ffmpeg: ffmpeg,
      overlay: overlayFrom(spritePath()),
      act: finish,
    );
    expect(output.existsSync(), isTrue);
  });

  test('one that fails while the overlay is written says why', () async {
    final ffmpeg = _Ffmpeg(stdin: _Pipe(accepts: 3));
    await expectLater(
      encode(
        ffmpeg: ffmpeg,
        overlay: overlayFrom(spritePath()),
        act: (_, _) {
          ffmpeg.err.add(utf8.encode('No space left on device\n'));
          ffmpeg.end(1);
        },
      ),
      throwsA(
        isA<TranscodeException>().having(
          (e) => e.message,
          'message',
          contains('No space left'),
        ),
      ),
    );
  });

  test('an overlay that cannot be drawn stops ffmpeg', () async {
    final ffmpeg = _Ffmpeg();
    await expectLater(
      encode(
        ffmpeg: ffmpeg,
        overlay: overlayFrom(p.join(dir.path, 'gone.png')),
        act: (_, _) {},
      ),
      throwsA(isA<TranscodeException>()),
    );
    expect(ffmpeg.killedWith, isNotNull);
    expectClean();
  });
}
