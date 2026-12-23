import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

const _identity = <double>[
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// What the viewer does to deep water: much more red, taken from the other
/// channels, and less blue.
const _underwater = <double>[
  1.9, 0.4, 0.2, 0, 12, //
  0, 1.1, 0, 0, 4, //
  0, 0.1, 0.7, 0, -6, //
  0, 0, 0, 1, 0, //
];

/// ffmpeg's table filters, as far as these tables use them.
class _Ffmpeg {
  _Ffmpeg(this.dir);

  final Directory dir;
  final _files = <String, (int, List<List<double>>)>{};

  (int, List<List<double>>) _cube(String name) => _files.putIfAbsent(name, () {
    final lines = File(p.join(dir.path, name)).readAsLinesSync();
    return (
      int.parse(lines.first.split(' ').last),
      [
        for (final line in lines.skip(1))
          [for (final v in line.split(' ')) double.parse(v)],
      ],
    );
  });

  List<double> run(String filters, List<double> rgb) {
    var out = rgb;
    for (final filter in filters.split(',').where((f) => f.isNotEmpty)) {
      final name = RegExp(r'file=([a-z0-9]+\.cube)').firstMatch(filter)![1]!;
      final (size, table) = _cube(name);
      out = filter.startsWith('lut1d')
          ? [for (var ch = 0; ch < 3; ch++) _line(out[ch], size, table, ch)]
          : _box(out, size, (i) => table[i]);
    }
    return out;
  }

  double _line(double v, int size, List<List<double>> table, int ch) {
    final at = v.clamp(0.0, 1.0) * (size - 1);
    final low = at.floor(), high = math.min(low + 1, size - 1);
    return table[low][ch] + (table[high][ch] - table[low][ch]) * (at - low);
  }

  static List<double> _box(
    List<double> rgb,
    int size,
    List<double> Function(int index) table,
  ) {
    final at = [for (final v in rgb) v.clamp(0.0, 1.0) * (size - 1)];
    final low = [for (final a in at) math.min(a.floor(), size - 2)];
    final out = [0.0, 0.0, 0.0];
    for (var corner = 0; corner < 8; corner++) {
      var weight = 1.0, index = 0, stride = 1;
      for (var axis = 0; axis < 3; axis++) {
        final up = corner >> axis & 1;
        final part = at[axis] - low[axis];
        weight *= up == 1 ? part : 1 - part;
        index += (low[axis] + up) * stride;
        stride *= size;
      }
      final value = table(index);
      for (var ch = 0; ch < 3; ch++) {
        out[ch] += weight * value[ch];
      }
    }
    return out;
  }

  static List<double> hald(Uint8List frame, List<double> rgb) {
    final planes = ByteData.sublistView(frame);
    double at(int plane, int i) =>
        planes.getFloat32((plane * 64 + i) * 4, Endian.little);
    return _box(rgb, 4, (i) => [at(2, i), at(0, i), at(1, i)]);
  }
}

/// The colour tables ffmpeg corrects video with (issue #3606).
void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('linux_tables');
    addTearDown(() => dir.delete(recursive: true));
  });

  Uint8List haldFile() =>
      File(p.join(dir.path, LinuxColorTables.haldFile)).readAsBytesSync();

  for (final transfer in SignalTransfer.values) {
    test('the ${transfer.name} chain is the colour formula', () async {
      final tables = await writeLinuxColorTables(
        dir,
        timeline: ColorTimeline([
          ColorTimelineKey(timeMs: 0, matrix: _underwater),
        ]),
        transfer: transfer,
      );
      final ffmpeg = _Ffmpeg(dir);
      final hald = haldFile();
      var worst = 0.0;
      List<double>? at;
      // Down to no red at all, as deep water has.
      const levels = [0.0, 0.02, 0.05, 0.13, 0.3, 0.5, 0.75];
      for (final r in levels) {
        for (final g in levels) {
          for (final b in levels) {
            final want = correctPixel([r, g, b], _underwater, transfer);
            final got = ffmpeg.run(
              tables.after,
              _Ffmpeg.hald(hald, ffmpeg.run(tables.before, [r, g, b])),
            );
            for (var ch = 0; ch < 3; ch++) {
              final off = (got[ch].clamp(0.0, 1.0) - want[ch]).abs();
              if (off > worst) (worst, at) = (off, [r, g, b]);
            }
          }
        }
      }
      expect(worst, lessThan(0.004), reason: 'worst at $at');
    });
  }

  test('SDR needs no table but the changing one', () async {
    final tables = await writeLinuxColorTables(
      dir,
      timeline: ColorTimeline([ColorTimelineKey(timeMs: 0, matrix: _identity)]),
      transfer: SignalTransfer.sdr,
      overlay: true,
    );
    expect((tables.before, tables.after, tables.overlayMap), ('', '', ''));
    expect(dir.listSync().map((f) => p.basename(f.path)), ['hald.raw']);
  });

  test('a correction that never changes is one table, and again', () async {
    final tables = await writeLinuxColorTables(
      dir,
      timeline: ColorTimeline([
        ColorTimelineKey(timeMs: 0, matrix: _underwater),
      ]),
      transfer: SignalTransfer.sdr,
    );
    final table = linuxHaldTable(_underwater, SignalTransfer.sdr);
    expect(haldFile(), [...table, ...table]);
    expect(tables.count, 1);
  });

  test(
    'a changing one has a table for every moment up to its last key',
    () async {
      final timeline = ColorTimeline([
        ColorTimelineKey(timeMs: 0, matrix: _identity),
        ColorTimelineKey(timeMs: 2000, matrix: _underwater),
      ]);
      final tables = await writeLinuxColorTables(
        dir,
        timeline: timeline,
        transfer: SignalTransfer.sdr,
      );
      final file = haldFile();
      const frame = 8 * 8 * 3 * 4;
      expect(tables.count, 51);
      expect(file, hasLength(52 * frame));
      // The last is there twice, for the filter that holds it.
      for (final last in [50, 51]) {
        expect(
          Uint8List.sublistView(file, last * frame, (last + 1) * frame),
          linuxHaldTable(_underwater, SignalTransfer.sdr),
        );
      }
      // The 26th is used from 1000 ms, and taken at 1020.
      expect(
        Uint8List.sublistView(file, 25 * frame, 26 * frame),
        linuxHaldTable(timeline.matrixAt(1020), SignalTransfer.sdr),
      );
    },
  );

  test("an overlay's white is SDR reference white in HDR", () async {
    for (final (transfer, white) in [
      (SignalTransfer.pq, pqInverseEotf(203)),
      (SignalTransfer.hlg, 0.75),
    ]) {
      final tables = await writeLinuxColorTables(
        dir,
        timeline: ColorTimeline([
          ColorTimelineKey(timeMs: 0, matrix: _identity),
        ]),
        transfer: transfer,
        overlay: true,
      );
      final ffmpeg = _Ffmpeg(dir);
      for (final v in ffmpeg.run(tables.overlayMap, [1, 1, 1])) {
        expect(v, closeTo(white, 0.001));
      }
      for (final v in ffmpeg.run(tables.overlayMap, [0, 0, 0])) {
        expect(v, closeTo(0, 0.001));
      }
    }
  });
}
