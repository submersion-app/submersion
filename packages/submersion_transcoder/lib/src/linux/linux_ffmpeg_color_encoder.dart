import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:submersion_transcoder/src/color_encoder.dart';
import 'package:submersion_transcoder/src/color_math.dart';
import 'package:submersion_transcoder/src/color_timeline.dart';
import 'package:submersion_transcoder/src/ffmpeg_codec_list.dart';
import 'package:submersion_transcoder/src/finish_copy.dart';
import 'package:submersion_transcoder/src/linux/linux_color_command.dart';
import 'package:submersion_transcoder/src/linux/linux_color_tables.dart';
import 'package:submersion_transcoder/src/linux/linux_overlay_canvas.dart';
import 'package:submersion_transcoder/src/linux/linux_overlay_stream.dart';
import 'package:submersion_transcoder/src/linux/linux_source_info.dart';
import 'package:submersion_transcoder/src/mp4_recording_info.dart';
import 'package:submersion_transcoder/src/overlay_timeline.dart';
import 'package:submersion_transcoder/src/process_runner.dart';
import 'package:submersion_transcoder/src/transcode_engine.dart';

/// Starts a process, as [Process.start] does; a seam for tests.
typedef FfmpegStarter =
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      String? workingDirectory,
    });

Future<Process> _start(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
}) => Process.start(executable, arguments, workingDirectory: workingDirectory);

/// The colour encoder on Linux (issue #3606): the diver's own ffmpeg, fed
/// the correction as small tables ([LinuxColorTables]) and an export's
/// overlay as pictures on its standard input. ffmpeg without x264 (or x265
/// for an HEVC copy) cannot do it, and says so as a
/// [TranscodeUnsupportedException].
class LinuxFfmpegColorEncoder implements ColorEncoder {
  LinuxFfmpegColorEncoder({
    TranscoderProcessRunner? runner,
    FfmpegStarter start = _start,
  }) : _runner = runner ?? SystemProcessRunner(),
       _startProcess = start;

  final TranscoderProcessRunner _runner;
  final FfmpegStarter _startProcess;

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
    _checkCancel(cancel);
    final tmp = File('${output.path}.tmp');
    Directory? work;
    try {
      final kept = await readMp4RecordingInfo(source);
      final info = await _or(cancel, _probe(source));
      final hdr10 = info.transfer == SignalTransfer.pq
          ? await _or(cancel, _hdr10(source, info))
          : (masterDisplay: null, maxCll: null);
      await _or(cancel, _checkEncoder(info));
      final help = await _or(
        cancel,
        _runner.run('ffmpeg', const ['-hide_banner', '-h', 'long']),
      );

      work = await Directory.systemTemp.createTemp('colour_encode');
      final size = linuxStoredSize(info, shortSide: outputShortSide);
      // Only MP4 has the matrix itself; of any other file ffprobe tells it.
      final recording = Mp4RecordingInfo(
        created: kept.created,
        location: kept.location,
        videoMatrix: kept.videoMatrix ?? linuxTurnMatrix(info.rotation, size),
      );
      final turn = _turnOf(recording.videoMatrix);
      final frame = _shownSize(size, turn);
      final laidOutOn = overlay == null
          ? null
          : await readMp4DisplaySize(source);
      final drawn = overlay == null || laidOutOn == null
          ? overlay
          : overlayFittedTo(
              overlay,
              scaledOutputSize(
                width: laidOutOn.width,
                height: laidOutOn.height,
                shortSide: outputShortSide,
              ),
              frame,
            );
      final area = drawn == null
          ? null
          : overlayAreaOf(drawn, width: frame.width, height: frame.height);
      // Not raced with a cancel: it writes into the folder deleted below.
      final tables = await writeLinuxColorTables(
        work,
        timeline: timeline,
        transfer: info.transfer,
        overlay: area != null,
      );
      _checkCancel(cancel);
      final clipEndMs = info.durationMs > 0
          ? info.startMs + info.durationMs
          : overlay?.placements.fold(0, (end, p) => math.max(end, p.endMs));
      await _run(
        linuxColorArguments(
          source: source.absolute.path,
          output: tmp.absolute.path,
          info: info,
          tables: tables,
          size: size,
          frameTimes: linuxFrameTimesArguments(help.stdout),
          hdr10: hdr10,
          location: recording.location,
          overlay: area == null
              ? null
              : (area: area, rate: linuxOverlayRate(drawn!)),
          turn: turn,
        ),
        folder: work,
        info: info,
        cancel: cancel,
        onProgress: onProgress,
        pictures: area == null
            ? null
            : linuxOverlayFrames(drawn!, area, endMs: clipEndMs ?? 0),
      );
      _checkCancel(cancel);
      if (!await tmp.exists() || await tmp.length() == 0) {
        throw const TranscodeException('ffmpeg wrote no copy');
      }
      // Before it takes its name, so an output is always a finished one.
      await finishCopy(
        source: source,
        output: tmp,
        recording: recording,
        outputShortSide: outputShortSide,
        replaceMatrix: true,
      );
      await tmp.rename(output.path);
      onProgress?.call(1.0);
    } on FileSystemException catch (e) {
      throw TranscodeException('writing the copy failed: $e');
    } finally {
      await _delete(tmp);
      if (work != null) await _delete(work);
    }
  }

  /// Runs ffmpeg in [folder] to its end, or until [cancel].
  Future<void> _run(
    List<String> arguments, {
    required Directory folder,
    required LinuxSourceInfo info,
    required ColorEncodeCancel? cancel,
    required void Function(double fraction)? onProgress,
    required Stream<List<int>>? pictures,
  }) async {
    final Process process;
    try {
      process = await _startProcess(
        'ffmpeg',
        arguments,
        workingDirectory: folder.path,
      );
    } on ProcessException catch (e) {
      throw TranscodeUnsupportedException('ffmpeg did not start: ${e.message}');
    }
    // Under way, though ffmpeg says nothing until it has written a second or
    // so of the clip.
    onProgress?.call(0);
    // Killed outright: what it would still write is thrown away.
    void stop() => process.kill(ProcessSignal.sigkill);
    var running = true;
    unawaited(
      cancel?.whenCancelled.then((_) {
        if (running) stop();
      }),
    );

    Object? drawingFailure;
    Future<void> feed() async {
      try {
        if (pictures != null) await process.stdin.addStream(pictures);
        await process.stdin.close();
      } on IOException {
        // ffmpeg closed its end: it has the whole clip, or it failed, which
        // its exit code tells.
      } on Object catch (e) {
        drawingFailure = e;
        stop();
      }
    }

    final feeding = feed();
    final complaints = _Tail();
    final reading = [
      process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach(_progress(info, onProgress)),
      process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .forEach(complaints.add),
    ];
    final code = await process.exitCode;
    running = false;
    await Future.wait(reading);
    await feeding;
    _checkCancel(cancel);
    if (drawingFailure case final failure?) {
      throw failure is TranscodeException
          ? failure
          : TranscodeException('drawing the overlay failed: $failure');
    }
    if (code != 0) {
      throw TranscodeException('ffmpeg exited $code: $complaints');
    }
  }

  /// Reads ffmpeg's `-progress` lines. Reported fractions only rise, and
  /// stop short of 1: the copy is not finished when ffmpeg is.
  static void Function(String line) _progress(
    LinuxSourceInfo info,
    void Function(double fraction)? onProgress,
  ) {
    var reported = 0.0;
    return (line) {
      const key = 'out_time_us=';
      if (onProgress == null || info.durationMs <= 0 || !line.startsWith(key)) {
        return;
      }
      final us = int.tryParse(line.substring(key.length));
      if (us == null) return;
      final done = ((us / 1000 - info.startMs) / info.durationMs).clamp(
        0.0,
        0.99,
      );
      if (done <= reported) return;
      reported = done;
      onProgress(done);
    };
  }

  Future<LinuxSourceInfo> _probe(File source) async {
    final result = await _runner.run('ffprobe', [
      ...['-v', 'error'],
      ...['-print_format', 'json'],
      '-show_format',
      '-show_streams',
      source.absolute.path,
    ]);
    if (result.exitCode == 127) {
      throw const TranscodeUnsupportedException('ffprobe is not installed');
    }
    final info = result.exitCode == 0
        ? parseLinuxSourceInfo(result.stdout)
        : null;
    if (info == null) {
      throw TranscodeException('no video could be read: ${result.stderr}');
    }
    if (info.lostAllAudio) {
      throw const TranscodeUnsupportedException(
        "ffmpeg cannot read the video's sound",
      );
    }
    return info;
  }

  Future<Hdr10Metadata> _hdr10(File source, LinuxSourceInfo info) async {
    final result = await _runner.run('ffprobe', [
      ...['-v', 'error'],
      ...['-print_format', 'json'],
      ...['-select_streams', '${info.videoIndex}'],
      ...['-read_intervals', '%+#1'],
      '-show_frames',
      source.absolute.path,
    ]);
    return parseHdr10Metadata(result.stdout);
  }

  Future<void> _checkEncoder(LinuxSourceInfo info) async {
    final name = info.copiesAsH264 ? 'libx264' : 'libx265';
    final result = await _runner.run('ffmpeg', const [
      '-hide_banner',
      '-encoders',
    ]);
    if (result.exitCode != 0 || !ffmpegLists(result.stdout, name)) {
      throw TranscodeUnsupportedException('ffmpeg has no $name encoder');
    }
  }

  /// A stored frame of [size] as [turn] shows it, in its own pixels.
  static ({int width, int height}) _shownSize(
    ({int width, int height}) size,
    List<double> turn,
  ) => turn[1].abs() > turn[0].abs()
      ? (width: size.height, height: size.width)
      : size;

  /// The rotation part (a, b, c, d) of a track [matrix].
  static List<double> _turnOf(List<int>? matrix) => matrix == null
      ? const [1, 0, 0, 1]
      : [
          for (final i in const [0, 1, 3, 4]) matrix[i] / 65536,
        ];

  static void _checkCancel(ColorEncodeCancel? cancel) {
    if (cancel?.isCancelled ?? false) throw const TranscodeCancelledException();
  }

  /// [work], or a [TranscodeCancelledException] as soon as [cancel] asks;
  /// [work] then ends by itself.
  static Future<T> _or<T>(ColorEncodeCancel? cancel, Future<T> work) =>
      cancel == null
      ? work
      : Future.any([
          work,
          cancel.whenCancelled.then(
            (_) => throw const TranscodeCancelledException(),
          ),
        ]);

  static Future<void> _delete(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException {
      // Temp files; nothing depends on their going.
    }
  }
}

/// The end of what ffmpeg wrote to stderr: a broken clip can make it
/// complain about every frame.
class _Tail {
  static const _most = 2000;
  var _text = '';

  void add(String more) {
    final all = _text + more;
    _text = all.length <= _most ? all : all.substring(all.length - _most);
  }

  @override
  String toString() => _text.trim();
}
