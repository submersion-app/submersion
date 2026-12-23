import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:submersion_transcoder/src/color_math.dart';
import 'package:submersion_transcoder/src/color_timeline.dart';

/// How ffmpeg applies the colour formula of `color_math.dart` (issue #3606).
///
/// The part that changes over the clip is the timeline's matrix. It is
/// affine, so a 4x4x4 table in floating point (a level 2 Hald CLUT, 8 by 8
/// pixels) reproduces it exactly, and ffmpeg's `haldclut` filter takes one
/// such table per moment as a tiny video. HDR's curves never change: they
/// are one-dimensional tables, and the primaries 2x2x2 ones, in `.cube`
/// files either side of it. One 3D table of the whole HDR formula would be
/// far off where a channel is near black, as red is in deep water.
///
/// ffmpeg clips what goes INTO a table to 0..1 and ignores a `.cube`
/// file's DOMAIN_MIN, so values are carried between HDR stages scaled to
/// 0..1 over the ranges in [_Hdr].
class LinuxColorTables {
  const LinuxColorTables({
    required this.count,
    required this.before,
    required this.after,
    required this.overlayMap,
  });

  /// How many tables there are over time. [haldFile] holds the last once
  /// more.
  final int count;

  /// Filters from the signal to what the table corrects, each ending in a
  /// comma; empty for SDR, whose table works on the signal itself.
  final String before;

  /// Filters from the corrected values back to the signal, each starting
  /// with a comma; empty for SDR.
  final String after;

  /// The filter that takes an overlay's colours to the clip's signal, white
  /// at SDR reference white; empty for SDR.
  final String overlayMap;

  /// The tables over time, raw `gbrpf32le` frames of [haldSide] squared.
  static const haldFile = 'hald.raw';
  static const haldSide = 8;

  /// How long each table is used for.
  static const stepMs = 40;
}

/// Writes the tables for [timeline] into [dir], on another isolate. The filters name the files alone, so ffmpeg has to
/// run in [dir]; no path then needs escaping for its filter syntax.
Future<LinuxColorTables> writeLinuxColorTables(
  Directory dir, {
  required ColorTimeline timeline,
  required SignalTransfer transfer,
  bool overlay = false,
}) async {
  final path = dir.path;
  // The table for the middle of its stretch, so a frame is at most half a
  // stretch from the colour the timeline gives it. The last is the last
  // key's, which is held from there on: a correction that never changes is
  // one table.
  final end = timeline.keys.length == 1 ? 0 : timeline.keys.last.timeMs;
  final count = (end / LinuxColorTables.stepMs).ceil() + 1;
  await Isolate.run(
    () => _writeAll(
      Directory(path),
      count: count,
      timeline: timeline,
      transfer: transfer,
      overlay: overlay,
    ),
  );
  if (transfer == SignalTransfer.sdr) {
    return LinuxColorTables(
      count: count,
      before: '',
      after: '',
      overlayMap: '',
    );
  }
  return LinuxColorTables(
    count: count,
    before:
        '${_curve('linear')},lut3d=file=to709.cube,'
        '${_curve('encode')},',
    after:
        ',${_curve('decode')},lut3d=file=to2020.cube,'
        '${_curve('lift')},${_curve('signal')}',
    overlayMap: overlay ? 'lut3d=file=overlay.cube' : '',
  );
}

String _curve(String name) => 'lut1d=file=$name.cube:interp=linear';

void _writeAll(
  Directory dir, {
  required int count,
  required ColorTimeline timeline,
  required SignalTransfer transfer,
  required bool overlay,
}) {
  File at(String name) => File.fromUri(dir.uri.resolve(name));
  final hald = at(LinuxColorTables.haldFile).openSync(mode: FileMode.write);
  try {
    const step = LinuxColorTables.stepMs;
    for (var i = 0; i < count - 1; i++) {
      hald.writeFromSync(
        linuxHaldTable(timeline.matrixAt(i * step + step ~/ 2), transfer),
      );
    }
    // Twice: ffmpeg's `loop`, which holds it, counts the frame it starts at
    // from 0 or from 1, by version.
    final last = linuxHaldTable(timeline.keys.last.matrix, transfer);
    hald
      ..writeFromSync(last)
      ..writeFromSync(last);
  } finally {
    hald.closeSync();
  }
  if (transfer == SignalTransfer.sdr) return;

  final hdr = _Hdr(transfer);
  at('linear.cube').writeAsStringSync(_cube1d(hdr.toLinear));
  at('to709.cube').writeAsStringSync(_cube3d(2, hdr.to709));
  at('encode.cube').writeAsStringSync(_cube1d(hdr.encode));
  at('decode.cube').writeAsStringSync(_cube1d(hdr.decode));
  at('to2020.cube').writeAsStringSync(_cube3d(2, hdr.to2020));
  at('lift.cube').writeAsStringSync(_cube1d(hdr.lift));
  at('signal.cube').writeAsStringSync(_cube1d(hdr.signal));
  if (overlay) {
    at('overlay.cube').writeAsStringSync(_cube3d(33, hdr.overlay));
  }
}

/// The level 2 Hald table of [matrix] (a [ColorTimelineKey.matrix]), as raw
/// `gbrpf32le`: the green, blue, then red plane, red changing fastest.
Uint8List linuxHaldTable(List<double> matrix, SignalTransfer transfer) {
  const n = 4;
  const pixels = LinuxColorTables.haldSide * LinuxColorTables.haldSide;
  final sdr = transfer == SignalTransfer.sdr;
  final low = sdr ? 0.0 : _Hdr.encodedLow;
  final span = sdr ? 1.0 : _Hdr.encodedHigh - _Hdr.encodedLow;
  final out = ByteData(pixels * 3 * 4);
  for (var i = 0; i < pixels; i++) {
    final rgb = [
      for (final step in [i % n, i ~/ n % n, i ~/ (n * n)])
        low + span * step / (n - 1),
    ];
    for (var row = 0; row < 3; row++) {
      final m = row * 5;
      final value =
          matrix[m] * rgb[0] +
          matrix[m + 1] * rgb[1] +
          matrix[m + 2] * rgb[2] +
          matrix[m + 3] +
          matrix[m + 4] / 255;
      final plane = const [2, 0, 1][row];
      out.setFloat32(
        (plane * pixels + i) * 4,
        (value - low) / span,
        Endian.little,
      );
    }
  }
  return out.buffer.asUint8List();
}

/// The HDR stages, each from 0..1 to 0..1 of its own ranges.
class _Hdr {
  _Hdr(this.transfer)
    : _white = transfer == SignalTransfer.pq
          ? pqReferenceWhiteNits
          : hlgInverseOetf(0.75),
      _peak = transfer == SignalTransfer.pq
          ? 10000 / pqReferenceWhiteNits
          : hlgInverseOetf(1) / hlgInverseOetf(0.75);

  final SignalTransfer transfer;

  /// SDR reference white in the transfer's own light units.
  final double _white;

  /// The brightest the signal holds, SDR reference white being 1.
  final double _peak;

  /// The range of extended sRGB the correction works in. The brightest
  /// BT.2020 colour is 6.6 there and the most negative -4.5; past the top,
  /// every corrected value is over the signal's peak anyway.
  static const encodedLow = -6.0;
  static const encodedHigh = 8.0;

  static final _linearLow = srgbDecodeExtended(encodedLow);
  static final _linearHigh = srgbDecodeExtended(encodedHigh);
  late final double _liftHigh = srgbEncodeExtended(_peak);

  double _light(double signal) =>
      (transfer == SignalTransfer.pq
          ? pqEotf(signal)
          : hlgInverseOetf(signal)) /
      _white;

  double _signal(double light) =>
      (transfer == SignalTransfer.pq
              ? pqInverseEotf(light * _white)
              : hlgOetf(light * _white))
          .clamp(0.0, 1.0);

  double toLinear(double v) => _light(v) / _peak;

  // BT.709's colours lie between -0.66 and 1.66 of BT.2020's.
  List<double> to709(List<double> v) => [
    for (final l in _mul(bt2020To709, [for (final c in v) c * _peak]))
      (l + _peak) / (3 * _peak),
  ];

  double encode(double v) =>
      (srgbEncodeExtended(v * 3 * _peak - _peak) - encodedLow) /
      (encodedHigh - encodedLow);

  double decode(double v) =>
      (srgbDecodeExtended(encodedLow + v * (encodedHigh - encodedLow)) -
          _linearLow) /
      (_linearHigh - _linearLow);

  // Light under none comes out negative, which the next table clips to its
  // first entry: black lands exactly on it.
  List<double> to2020(List<double> v) => [
    for (final l in _mul(bt709To2020, [
      for (final c in v) _linearLow + c * (_linearHigh - _linearLow),
    ]))
      l / _peak,
  ];

  // The signal's curve is far too steep near black to go straight there
  // from light; through the gentler sRGB curve both steps stay accurate.
  double lift(double v) => srgbEncodeExtended(v * _peak) / _liftHigh;

  double signal(double v) => _signal(srgbDecodeExtended(v * _liftHigh));

  List<double> overlay(List<double> v) => [
    for (final l in _mul(bt709To2020, [
      for (final c in v) srgbDecodeExtended(c),
    ]))
      _signal(l < 0 ? 0 : l),
  ];
}

List<double> _mul(List<double> m, List<double> v) => [
  for (var r = 0; r < 3; r++)
    m[r * 3] * v[0] + m[r * 3 + 1] * v[1] + m[r * 3 + 2] * v[2],
];

/// As many entries as ffmpeg takes.
const _curveSize = 65536;

String _cube1d(double Function(double v) f) {
  final out = StringBuffer('LUT_1D_SIZE $_curveSize\n');
  for (var i = 0; i < _curveSize; i++) {
    final v = _text(f(i / (_curveSize - 1)));
    out.writeln('$v $v $v');
  }
  return out.toString();
}

String _cube3d(int size, List<double> Function(List<double> rgb) f) {
  final out = StringBuffer('LUT_3D_SIZE $size\n');
  double at(int i) => i / (size - 1);
  for (var b = 0; b < size; b++) {
    for (var g = 0; g < size; g++) {
      for (var r = 0; r < size; r++) {
        out.writeln(f([at(r), at(g), at(b)]).map(_text).join(' '));
      }
    }
  }
  return out.toString();
}

String _text(double v) => v.toStringAsPrecision(9);
