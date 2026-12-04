import 'dart:async';
import 'dart:typed_data';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/vision_analysis.dart';
import 'package:submersion/features/species_id/domain/entities/vision_memory.dart';

/// Free memory below which live naming pauses (issue #5122): the camera and
/// identification together are what got the app killed on a phone, so the
/// names go before the camera does.
const int liveNamingMemoryMarginBytes = 512 * 1024 * 1024;

/// Boxes overlapping at least this much in two frames are one animal.
const double liveTrackIou = 0.3;

/// One camera frame, encoded, and when it was taken.
class LiveFrame {
  const LiveFrame(this.jpeg);

  final Uint8List jpeg;
}

/// Why live naming is not running.
enum LivePause { memory }

/// An animal in the preview: where it is, the suggestion for it (null for
/// none), and which animal it is across frames.
///
/// The suggestion is the candidate, not its name: the pack's name is English,
/// and only the overlay knows the diver's language (issue #656).
class LiveBox {
  const LiveBox({
    required this.box,
    required this.candidate,
    required this.track,
  });

  final IdentificationBox box;
  final PackCandidate? candidate;
  final int track;
}

/// What the preview shows: the animals in the last frame named, or why
/// nothing is named.
class LiveLabels {
  const LiveLabels.boxes(this.boxes) : pause = null;
  const LiveLabels.paused(this.pause) : boxes = const [];

  final List<LiveBox> boxes;
  final LivePause? pause;
}

/// Names what the camera sees, a frame at a time (issue #5122): a frame
/// every [interval] at most, never one while the last is still being
/// named (a newer frame is worth more than a queued one), and none while
/// memory runs short. Suggestions only, with no location: the camera may be
/// pointed at an aquarium or a photo on a screen.
class LiveNamingController {
  LiveNamingController({
    required Future<VisionAnalysis> Function(Uint8List jpeg) analyze,
    required Future<List<PackCandidate?>> Function(List<VisionDetection> found)
    name,
    required Future<VisionMemory> Function() memory,
    this.interval = const Duration(milliseconds: 250),
    this.memoryMarginBytes = liveNamingMemoryMarginBytes,
    DateTime Function() now = DateTime.now,
  }) : _analyze = analyze,
       _name = name,
       _memory = memory,
       _now = now;

  final Future<VisionAnalysis> Function(Uint8List jpeg) _analyze;
  final Future<List<PackCandidate?>> Function(List<VisionDetection> found)
  _name;
  final Future<VisionMemory> Function() _memory;
  final DateTime Function() _now;
  final Duration interval;
  final int memoryMarginBytes;

  final _labels = StreamController<LiveLabels>.broadcast();
  DateTime? _lastTaken;
  bool _busy = false;
  bool _closed = false;
  int _nextTrack = 0;
  List<LiveBox> _previous = const [];

  /// The labels, one event per frame named or skipped for memory.
  Stream<LiveLabels> get labels => _labels.stream;

  /// Whether a frame offered now would be named. The camera asks before it
  /// pays to encode one.
  bool get wantsFrame {
    if (_closed || _busy) return false;
    final last = _lastTaken;
    return last == null || _now().difference(last) >= interval;
  }

  /// Names [frame] if one is wanted now; drops it otherwise.
  Future<void> offer(LiveFrame frame) async {
    if (!wantsFrame) return;
    _busy = true;
    _lastTaken = _now();
    try {
      if (_short(await _memory())) {
        _previous = const [];
        _emit(const LiveLabels.paused(LivePause.memory));
        return;
      }
      final analysis = await _analyze(frame.jpeg);
      final candidates = await _name(analysis.detections);
      final found = [
        for (final d in analysis.detections)
          IdentificationBox(x: d.x, y: d.y, width: d.width, height: d.height),
      ];
      final tracks = _matchTracks(found);
      final boxes = [
        for (var i = 0; i < found.length; i++)
          LiveBox(
            box: found[i],
            candidate: i < candidates.length ? candidates[i] : null,
            track: tracks[i] ?? _nextTrack++,
          ),
      ];
      _previous = boxes;
      _emit(LiveLabels.boxes(boxes));
    } finally {
      _busy = false;
    }
  }

  bool _short(VisionMemory memory) {
    if (memory.lowMemory ?? false) return true;
    final available = memory.availableBytes;
    return available != null && available < memoryMarginBytes;
  }

  /// The previous frame's track each of [found] keeps, by index, or null
  /// for a new one. One to one: the pairs that overlap most are matched
  /// first, each previous box at most once, and only at [liveTrackIou] or
  /// more. Two animals over one earlier box never share its track (the
  /// overlay keys its labels by track).
  List<int?> _matchTracks(List<IdentificationBox> found) {
    final pairs = [
      for (var i = 0; i < found.length; i++)
        for (var j = 0; j < _previous.length; j++)
          if (_previous[j].box.iou(found[i]) case final iou
              when iou >= liveTrackIou)
            (i: i, j: j, iou: iou),
    ]..sort((a, b) => b.iou.compareTo(a.iou));
    final tracks = List<int?>.filled(found.length, null);
    final taken = <int>{};
    for (final pair in pairs) {
      if (tracks[pair.i] != null || taken.contains(pair.j)) continue;
      tracks[pair.i] = _previous[pair.j].track;
      taken.add(pair.j);
    }
    return tracks;
  }

  void _emit(LiveLabels labels) {
    if (!_closed) _labels.add(labels);
  }

  /// Stops naming. Frames offered after are dropped.
  Future<void> dispose() async {
    _closed = true;
    await _labels.close();
  }
}
