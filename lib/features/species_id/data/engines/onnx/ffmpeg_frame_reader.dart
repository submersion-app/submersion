import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';
import 'package:submersion/features/species_id/data/engines/onnx/frame_reader.dart';
import 'package:submersion/features/species_id/data/engines/onnx/pipeline/pixels.dart';
import 'package:submersion/features/species_id/domain/services/vision_engine.dart';

/// [FrameReader] on Linux (issue #5195): frames are piped out of the
/// `ffmpeg` command as raw RGBA, and `ffprobe` reads a video's size, turn
/// and length. Linux has no system video framework the app links, and the
/// app already calls `ffmpeg` there to compress videos, so a machine
/// without it scans photos only (`visionVideoRuns` stays off).
///
/// Pass 1 keeps one decoder running per open video, reading in order, and
/// starts a new one when the engine asks for an earlier time, one more than
/// [restartAheadMs] past the last frame given, or another size. Each
/// frame's time comes from ffmpeg's `showinfo` filter on stderr, paired
/// with the frames on stdout in order.
///
/// Nothing waits forever: identification runs one job at a time, so a probe
/// or a read that stalls (a network share that stops answering) would hold
/// up every scan after it. A probe past [probeTimeout] or a frame read past
/// [frameTimeout] is stopped, and a decoder that gives no output at all for
/// [stallTimeout] (ffmpeg logs progress twice a second while it works) is
/// given up on; each fails as `decode_failed`.
class FfmpegFrameReader implements FrameReader {
  FfmpegFrameReader({
    FfmpegLauncher launcher = const SystemFfmpegLauncher(),
    this.probeTimeout = const Duration(seconds: 30),
    this.frameTimeout = const Duration(seconds: 30),
    this.stallTimeout = const Duration(seconds: 60),
  }) : _launcher = launcher;

  final Duration probeTimeout;
  final Duration frameTimeout;
  final Duration stallTimeout;

  /// How far past the last frame given the running decoder is still read
  /// on rather than restarted at the time asked.
  static const restartAheadMs = 5000;

  final FfmpegLauncher _launcher;
  final _videos = <int, _ProbedVideo>{};
  final _decoders = <int, _Decoder>{};
  var _nextHandle = 1;

  @override
  Future<OpenedVideo> open(String path) async {
    final FfmpegRunResult result;
    try {
      result = await _launcher.run('ffprobe', [
        '-v',
        'error',
        // V, not v: the first video stream that is not an attached
        // picture, such as cover art.
        '-select_streams',
        'V:0',
        '-show_entries',
        'stream=width,height,duration:stream_tags=rotate'
            ':stream_side_data=rotation'
            ':format=duration,start_time',
        '-of',
        'json',
        path,
      ], timeout: probeTimeout);
    } on FfmpegMissingException {
      throw const VisionEngineException('unsupported', 'ffprobe not found');
    } on TimeoutException {
      throw const VisionEngineException(
        'decode_failed',
        'ffprobe did not answer in time',
      );
    }
    if (result.exitCode != 0) {
      throw const VisionEngineException(
        'decode_failed',
        'ffprobe could not read the video',
      );
    }
    final video = _ProbedVideo.parse(path, result.stdout);
    if (video == null) {
      throw const VisionEngineException('decode_failed', 'no video stream');
    }
    final handle = _nextHandle++;
    _videos[handle] = video;
    return (
      handle: handle,
      width: video.width,
      height: video.height,
      durationMs: video.durationMs,
    );
  }

  @override
  Future<VideoFrame?> next(
    int handle, {
    required int atOrAfterMs,
    required int maxSide,
  }) async {
    final video = _video(handle);
    var decoder = _decoders[handle];
    if (decoder == null || !decoder.reaches(atOrAfterMs, maxSide)) {
      decoder?.stop();
      _decoders.remove(handle);
      decoder = await _startDecoder(video, atOrAfterMs, maxSide);
      _decoders[handle] = decoder;
    }
    while (true) {
      final frame = await decoder.take();
      if (frame == null) return null;
      if (frame.ms >= atOrAfterMs) {
        decoder.lastMs = frame.ms;
        return frame;
      }
    }
  }

  @override
  Future<RgbaImage?> frameAt(int handle, int ms, {required int maxSide}) async {
    final video = _video(handle);
    final (width, height) = video.scaledTo(maxSide);
    final process = await _start([
      '-hide_banner',
      '-nostdin',
      '-loglevel',
      'error',
      '-ss',
      _seconds(ms),
      '-i',
      video.path,
      ..._videoOnly,
      '-frames:v',
      '1',
      '-vf',
      'scale=$width:$height:flags=area',
      ..._rawRgba,
    ]);
    final bytes = BytesBuilder(copy: false);
    try {
      await Future.wait([
        process.stdout.forEach(bytes.add),
        process.stderrLines.drain<void>(),
        process.exitCode,
      ]).timeout(frameTimeout);
    } on TimeoutException {
      process.kill();
      throw const VisionEngineException(
        'decode_failed',
        'ffmpeg did not give the frame in time',
      );
    } on Object catch (e) {
      throw VisionEngineException('decode_failed', 'ffmpeg failed: $e');
    }
    if (bytes.isEmpty) return null;
    final rgba = bytes.takeBytes();
    if (rgba.length != width * height * 4) {
      throw const VisionEngineException(
        'decode_failed',
        'ffmpeg returned a frame of the wrong size',
      );
    }
    return RgbaImage(width, height, rgba);
  }

  @override
  Future<void> close(int handle) async {
    _decoders.remove(handle)?.stop();
    _videos.remove(handle);
  }

  /// A PC is not stopped for heat, as the Windows reader reports; the
  /// engine reads Linux memory itself.
  @override
  Future<DeviceState> deviceState() async =>
      (thermalSevere: false, lowMemory: false, availableBytes: 0);

  _ProbedVideo _video(int handle) =>
      _videos[handle] ??
      (throw const VisionEngineException(
        'decode_failed',
        'the video is not open',
      ));

  Future<_Decoder> _startDecoder(
    _ProbedVideo video,
    int startMs,
    int maxSide,
  ) async {
    final (width, height) = video.scaledTo(maxSide);
    final process = await _start([
      '-hide_banner',
      '-nostdin',
      // showinfo logs each frame's time at the info level.
      '-loglevel',
      'info',
      // Keep the file's own times, so a frame's is its time in the video
      // once the stream's start is taken off; -ss stays relative to it.
      '-copyts',
      '-ss',
      _seconds(startMs),
      '-i',
      video.path,
      ..._videoOnly,
      '-vf',
      'scale=$width:$height:flags=area,showinfo',
      // One frame out for every frame showinfo logs: no duplicates added
      // or frames dropped to make a constant rate.
      '-fps_mode',
      'passthrough',
      ..._rawRgba,
    ]);
    return _Decoder(
      process,
      startMs: startMs,
      maxSide: maxSide,
      width: width,
      height: height,
      streamStartMs: video.startMs,
      stallTimeout: stallTimeout,
    );
  }

  Future<FfmpegProcess> _start(List<String> arguments) async {
    try {
      return await _launcher.start('ffmpeg', arguments);
    } on FfmpegMissingException {
      throw const VisionEngineException('unsupported', 'ffmpeg not found');
    }
  }

  static const _videoOnly = ['-map', '0:V:0', '-an', '-sn', '-dn'];
  static const _rawRgba = ['-f', 'rawvideo', '-pix_fmt', 'rgba', 'pipe:1'];

  static String _seconds(int ms) => (ms / 1000).toStringAsFixed(3);
}

/// What ffprobe said about a video, its size as shown (after its turn).
class _ProbedVideo {
  const _ProbedVideo({
    required this.path,
    required this.width,
    required this.height,
    required this.durationMs,
    required this.startMs,
  });

  final String path;
  final int width;
  final int height;
  final int durationMs;

  /// When the file's first frame is stamped; frame times count from here.
  final int startMs;

  static _ProbedVideo? parse(String path, String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final streams = decoded['streams'];
    if (streams is! List || streams.isEmpty || streams.first is! Map) {
      return null;
    }
    final stream = streams.first as Map;
    final width = stream['width'], height = stream['height'];
    if (width is! int || height is! int || width <= 0 || height <= 0) {
      return null;
    }
    final quarterTurn = _rotation(stream) % 180 != 0;
    final format = decoded['format'] is Map ? decoded['format'] as Map : null;
    double seconds(Object? v) => double.tryParse('$v') ?? 0;
    return _ProbedVideo(
      path: path,
      width: quarterTurn ? height : width,
      height: quarterTurn ? width : height,
      // The container's length, else the stream's: some files carry only
      // one, and a length of 0 would leave nothing to scan.
      durationMs:
          ((seconds(format?['duration']) > 0
                      ? seconds(format?['duration'])
                      : seconds(stream['duration'])) *
                  1000)
              .round(),
      startMs: (seconds(format?['start_time']) * 1000).round(),
    );
  }

  /// The stream's turn in degrees, 0 to 359: its display matrix side data,
  /// else the older `rotate` tag.
  static int _rotation(Map stream) {
    num? degrees;
    final sideData = stream['side_data_list'];
    if (sideData is List) {
      for (final entry in sideData) {
        if (entry is Map && entry['rotation'] is num) {
          degrees = entry['rotation'] as num;
          break;
        }
      }
    }
    final tags = stream['tags'];
    if (degrees == null && tags is Map) {
      degrees = num.tryParse('${tags['rotate']}');
    }
    return ((degrees ?? 0).round() % 360 + 360) % 360;
  }

  /// The size with the longer side at most [maxSide], never larger than
  /// the video.
  (int, int) scaledTo(int maxSide) {
    final longer = math.max(width, height);
    if (longer <= maxSide) return (width, height);
    final scale = maxSide / longer;
    return (
      math.max(1, (width * scale).round()),
      math.max(1, (height * scale).round()),
    );
  }
}

/// One running pass-1 decoder: frames from stdout paired in order with the
/// times showinfo logs on stderr.
class _Decoder {
  _Decoder(
    this._process, {
    required this.startMs,
    required this.maxSide,
    required this.width,
    required this.height,
    required this.streamStartMs,
    required this.stallTimeout,
  }) : _frameBytes = width * height * 4 {
    _out = _process.stdout.listen(
      _onBytes,
      onError: (Object _) => _endOut(),
      onDone: _endOut,
    );
    _err = _process.stderrLines.listen(
      _onLine,
      onError: (Object _) => _endErr(),
      onDone: _endErr,
    );
  }

  /// Frames queued before stdout is paused, so a long video is not decoded
  /// into memory faster than the engine samples it.
  static const _maxQueued = 4;

  /// Frames queued with no time to pair them with before the decoder gives
  /// up: its ffmpeg is not logging showinfo lines this reader can read, and
  /// reading on would only buffer the whole video.
  static const _maxUntimed = 32;

  static final _showinfo = RegExp(
    r'\bn:\s*\d+\s+pts:\s*-?\d+\s+pts_time:\s*(-?[0-9.]+)',
  );

  final FfmpegProcess _process;
  final int startMs;
  final int maxSide;
  final int width;
  final int height;
  final int streamStartMs;
  final Duration stallTimeout;
  final int _frameBytes;

  /// The time of the last frame given out; null before the first.
  int? lastMs;

  late final StreamSubscription<List<int>> _out;
  late final StreamSubscription<String> _err;
  final _pending = BytesBuilder(copy: false);
  final _frames = Queue<Uint8List>();
  final _times = Queue<int>();
  var _outDone = false;
  var _errDone = false;
  var _stopped = false;
  Completer<void>? _waiter;

  /// Whether a request for [atOrAfterMs] at [size] can be read on from
  /// here: at the same size, after the last frame given, and not so far
  /// ahead that seeking is quicker.
  bool reaches(int atOrAfterMs, int size) {
    if (size != maxSide) return false;
    final last = lastMs;
    if (last == null) {
      return atOrAfterMs >= startMs &&
          atOrAfterMs <= startMs + FfmpegFrameReader.restartAheadMs;
    }
    return atOrAfterMs > last &&
        atOrAfterMs <= last + FfmpegFrameReader.restartAheadMs;
  }

  /// The next frame in order with its time, or null at the end.
  Future<VideoFrame?> take() async {
    while (true) {
      if (_frames.isNotEmpty && _times.isNotEmpty) {
        final bytes = _frames.removeFirst();
        final ms = _times.removeFirst();
        if (_out.isPaused && _frames.length < _maxQueued ~/ 2) _out.resume();
        return VideoFrame(ms, RgbaImage(width, height, bytes));
      }
      if (_times.isEmpty && _frames.length >= _maxUntimed) {
        throw const VisionEngineException(
          'decode_failed',
          'ffmpeg gave no frame times',
        );
      }
      if (_outDone && _errDone) {
        if (_pending.isNotEmpty) {
          throw const VisionEngineException(
            'decode_failed',
            'ffmpeg ended part way through a frame',
          );
        }
        // A decoder that failed part way is not the end of the video; one
        // this reader stopped is.
        if (!_stopped && await _process.exitCode != 0) {
          throw const VisionEngineException(
            'decode_failed',
            'ffmpeg stopped with an error',
          );
        }
        return null;
      }
      if (_out.isPaused) _out.resume();
      final waiter = _waiter = Completer<void>();
      try {
        await waiter.future.timeout(stallTimeout);
      } on TimeoutException {
        throw const VisionEngineException(
          'decode_failed',
          'ffmpeg gave no output for too long',
        );
      }
    }
  }

  /// Ends the decoder; a take() still waiting returns null.
  void stop() {
    _out.cancel();
    _err.cancel();
    _process.kill();
    _frames.clear();
    _times.clear();
    _pending.clear();
    _stopped = true;
    _outDone = true;
    _errDone = true;
    _wake();
  }

  void _onBytes(List<int> chunk) {
    _pending.add(chunk);
    if (_pending.length >= _frameBytes) {
      final all = _pending.takeBytes();
      var offset = 0;
      while (all.length - offset >= _frameBytes) {
        _frames.add(Uint8List.sublistView(all, offset, offset + _frameBytes));
        offset += _frameBytes;
      }
      if (offset < all.length) _pending.add(Uint8List.sublistView(all, offset));
      if (_frames.length >= _maxQueued) _out.pause();
    }
    _wake();
  }

  void _onLine(String line) {
    final match = _showinfo.firstMatch(line);
    final seconds = match == null ? null : double.tryParse(match.group(1)!);
    if (seconds == null) return;
    _times.add((seconds * 1000).round() - streamStartMs);
    _wake();
  }

  void _endOut() {
    _outDone = true;
    _wake();
  }

  void _endErr() {
    _errDone = true;
    _wake();
  }

  void _wake() {
    final waiter = _waiter;
    _waiter = null;
    waiter?.complete();
  }
}
