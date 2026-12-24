import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:submersion_transcoder/src/linux/linux_overlay_canvas.dart';
import 'package:submersion_transcoder/src/overlay_timeline.dart';
import 'package:submersion_transcoder/src/transcode_engine.dart';

/// How many overlay pictures a second of video gets: as many as most clips
/// have frames when something moves, otherwise enough for a readout that
/// changes on the second.
int linuxOverlayRate(OverlayTimeline overlay) =>
    overlayMoves(overlay) ? 30 : 10;

/// The pictures of [overlay]'s [area] from the clip's start to [endMs],
/// [linuxOverlayRate] a second, as raw RGBA (issue #3606). Drawn on another
/// isolate, one picture ahead of the reader at most: a reader that pauses,
/// as ffmpeg's input does when it is full, holds the drawing too.
///
/// Fails with a [TranscodeException] when a sprite cannot be read.
Stream<List<int>> linuxOverlayFrames(
  OverlayTimeline overlay,
  OverlayArea area, {
  required int endMs,
}) async* {
  final rate = linuxOverlayRate(overlay);
  final count = (endMs * rate / 1000).ceil() + 1;
  final replies = ReceivePort();
  final incoming = StreamIterator<Object?>(replies);
  Isolate? worker;
  try {
    worker = await Isolate.spawn(_draw, (
      overlay,
      area,
      replies.sendPort,
    ), debugName: 'overlay canvas');
    await incoming.moveNext();
    final ask = incoming.current! as SendPort;
    // The middle of the picture's stretch, so a frame is at most half a
    // stretch from where the overlay should be.
    void askFor(int i) => ask.send((i + 0.5) * 1000 / rate);
    askFor(0);
    Uint8List? last;
    for (var i = 0; i < count; i++) {
      if (!await incoming.moveNext()) return;
      final reply = incoming.current;
      if (reply is String) {
        throw TranscodeException('drawing the overlay failed: $reply');
      }
      // Null when nothing changed since the last one.
      if (reply is TransferableTypedData) {
        last = reply.materialize().asUint8List();
      }
      if (i + 1 < count) askFor(i + 1);
      yield last!;
    }
  } finally {
    worker?.kill(priority: Isolate.immediate);
    await incoming.cancel();
  }
}

void _draw((OverlayTimeline, OverlayArea, SendPort) job) {
  final (overlay, area, reply) = job;
  final canvas = LinuxOverlayCanvas(overlay, area);
  final asked = ReceivePort();
  var sent = false;
  asked.listen((ms) {
    try {
      final changed = canvas.drawAt(ms as double);
      reply.send(
        changed || !sent
            ? TransferableTypedData.fromList([canvas.pixels])
            : null,
      );
      sent = true;
    } on Object catch (e) {
      reply.send('$e');
    }
  });
  reply.send(asked.sendPort);
}
