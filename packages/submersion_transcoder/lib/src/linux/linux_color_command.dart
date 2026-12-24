import 'dart:math' as math;

import 'package:submersion_transcoder/src/color_math.dart';
import 'package:submersion_transcoder/src/linux/linux_color_tables.dart';
import 'package:submersion_transcoder/src/linux/linux_overlay_canvas.dart';
import 'package:submersion_transcoder/src/linux/linux_source_info.dart';
import 'package:submersion_transcoder/src/overlay_timeline.dart';

/// The overlay pictures ffmpeg reads from its standard input: the [area] of
/// the displayed frame they cover, and how many come a second.
typedef LinuxOverlayInput = ({OverlayArea area, int rate});

/// The size the Linux encoder stores a copy of [info] at, brought down to
/// [shortSide] when given. Always even, which 4:2:0 encoders need.
({int width, int height}) linuxStoredSize(
  LinuxSourceInfo info, {
  int? shortSide,
}) {
  final size = scaledOutputSize(
    width: info.width,
    height: info.height,
    shortSide: shortSide,
  );
  return (width: size.width ~/ 2 * 2, height: size.height ~/ 2 * 2);
}

/// Bits a second for the copy: the source's, held between 4 and 100 Mbit/s;
/// for one brought down, in proportion to its pixels but not under what
/// keeps it clean (2.5 Mbit/s to 720p, 5 above). As on every platform.
int linuxCopyBitrate(LinuxSourceInfo info, ({int width, int height}) size) {
  final rate = info.videoBitrate.clamp(4000000, 100000000);
  final from = info.width * info.height, to = size.width * size.height;
  final short = math.min(size.width, size.height);
  if (short >= math.min(info.width, info.height) ~/ 2 * 2) return rate;
  final floor = short <= 720 ? 2500000 : 5000000;
  return math.min(rate, math.max(rate * to ~/ from, floor));
}

/// The track matrix (nine 16.16 values) that shows a stored frame of [size]
/// turned [degrees] counterclockwise, moved back to where it starts at the
/// corner; null for no turn.
List<int>? linuxTurnMatrix(int degrees, ({int width, int height}) size) {
  final (width: w, height: h) = size;
  final turn = switch (degrees) {
    90 => (a: 0, b: -1, c: 1, d: 0, x: 0, y: w),
    -90 => (a: 0, b: 1, c: -1, d: 0, x: h, y: 0),
    180 => (a: -1, b: 0, c: 0, d: -1, x: w, y: h),
    _ => null,
  };
  if (turn == null) return null;
  const one = 0x10000;
  return [
    ...[turn.a * one, turn.b * one, 0],
    ...[turn.c * one, turn.d * one, 0],
    ...[turn.x * one, turn.y * one, 0x40000000],
  ];
}

/// The options that write every frame at its own time, for the ffmpeg whose
/// `-h long` is [longHelp]. Left out, ffmpeg before 7 resamples an MP4 to a
/// constant rate, doubling and dropping frames. 5.1 renamed the option, and
/// later releases no longer take the old name.
List<String> linuxFrameTimesArguments(String longHelp) =>
    RegExp(r'^\s*-fps_mode\b', multiLine: true).hasMatch(longHelp)
    ? const ['-fps_mode', 'passthrough']
    : const ['-vsync', 'passthrough'];

/// The ffmpeg command that writes the corrected copy of [source] to
/// [output] (issue #3606). Run in the folder holding the [tables], whose
/// files it names bare: no path goes through ffmpeg's filter syntax.
///
/// Every option here exists from ffmpeg 4.4 on, but for [frameTimes], which
/// come from [linuxFrameTimesArguments]. With them and `-copyts` the frame
/// times are the source's own, late start included. The frame
/// stays as it is stored; [turn] (the a, b, c, d of the track's matrix) only
/// places the overlay, which is laid out on the displayed one.
List<String> linuxColorArguments({
  required String source,
  required String output,
  required LinuxSourceInfo info,
  required LinuxColorTables tables,
  required ({int width, int height}) size,
  required List<String> frameTimes,
  Hdr10Metadata hdr10 = (masterDisplay: null, maxCll: null),
  String? location,
  LinuxOverlayInput? overlay,
  List<double> turn = const [1, 0, 0, 1],
}) {
  final bitrate = linuxCopyBitrate(info, size);
  return [
    '-hide_banner',
    '-nostats',
    if (overlay == null) '-nostdin',
    ...['-v', 'error'],
    ...['-progress', 'pipe:1'],
    ...['-stats_period', '0.2'],
    '-y',
    '-copyts',
    '-noautorotate',
    // -copyts would keep a late clock in the copy, as an empty start.
    if (info.clockStartUs != 0) ...[
      '-itsoffset',
      (-info.clockStartUs / 1000000).toStringAsFixed(6),
    ],
    ...['-i', source],
    ..._rawInput(
      LinuxColorTables.haldFile,
      pixels: 'gbrpf32le',
      width: LinuxColorTables.haldSide,
      height: LinuxColorTables.haldSide,
      rate: 1000 ~/ LinuxColorTables.stepMs,
    ),
    if (overlay != null)
      ..._rawInput(
        'pipe:0',
        pixels: 'rgba',
        width: overlay.area.width,
        height: overlay.area.height,
        rate: overlay.rate,
      ),
    ...['-filter_complex', _filters(info, tables, size, overlay, turn)],
    ...['-map', '[out]'],
    for (final track in info.audio) ...['-map', '0:${track.index}'],
    // The date and the place go back in; nothing else the camera wrote does.
    ...['-map_metadata', '-1'],
    ...['-map_chapters', '-1'],
    if (location != null) ...['-metadata', 'location=$location'],
    ..._videoCodec(info, hdr10),
    ...['-b:v', '$bitrate'],
    // Without a cap a short busy clip comes out half as big again.
    ...['-maxrate', '${bitrate * 3 ~/ 2}'],
    ...['-bufsize', '${bitrate * 2}'],
    ...['-color_primaries', info.primaries],
    ...['-color_trc', _curveOption(info.trc)],
    ...['-colorspace', info.matrix],
    ...['-color_range', 'tv'],
    ...['-enc_time_base', '1:${info.timescale}'],
    ...frameTimes,
    ...['-video_track_timescale', '${info.timescale}'],
    for (final (i, track) in info.audio.indexed)
      if (track.copy) ...[
        '-c:a:$i',
        'copy',
      ] else ...[
        '-c:a:$i',
        'aac',
        '-b:a:$i',
        '${96 * math.max(1, track.channels)}k',
      ],
    ...['-movflags', '+faststart'],
    // The temp file's name ends in ".tmp", which names no format.
    ...['-f', 'mp4'],
    output,
  ];
}

/// The name `-color_trc` has for the curve ffprobe calls [trc]. Ubuntu's
/// ffmpeg (4.4, 6.1) knows these two by their gamma only, unlike its own
/// `setparams` filter; later ones take both names.
String _curveOption(String trc) => switch (trc) {
  'bt470m' => 'gamma22',
  'bt470bg' => 'gamma28',
  _ => trc,
};

List<String> _rawInput(
  String name, {
  required String pixels,
  required int width,
  required int height,
  required int rate,
}) => [
  ...['-f', 'rawvideo'],
  ...['-pixel_format', pixels],
  ...['-video_size', '${width}x$height'],
  ...['-framerate', '$rate'],
  ...['-i', name],
];

List<String> _videoCodec(LinuxSourceInfo info, Hdr10Metadata hdr10) {
  // At the source's own bitrate a slower preset buys little but time.
  if (info.copiesAsH264) {
    return const ['-c:v', 'libx264', '-preset', 'veryfast'];
  }
  return [
    ...['-c:v', 'libx265', '-preset', 'veryfast'],
    // The tag Apple's players ask of HEVC in MP4.
    ...['-tag:v', 'hvc1'],
    '-x265-params',
    [
      'log-level=error',
      if (info.transfer == SignalTransfer.pq) 'hdr10=1',
      if (hdr10.masterDisplay case final display?) 'master-display=$display',
      if (hdr10.maxCll case final light?) 'max-cll=$light',
    ].join(':'),
  ];
}

String _filters(
  LinuxSourceInfo info,
  LinuxColorTables tables,
  ({int width, int height}) size,
  LinuxOverlayInput? overlay,
  List<double> turn,
) {
  const exact = 'flags=lanczos+accurate_rnd+full_chroma_int+full_chroma_inp';
  final pixels = info.tenBit ? 'yuv420p10le' : 'yuv420p';
  final toVideo =
      'scale=out_color_matrix=${info.swsMatrix}:out_range=tv:$exact';
  // Side data describes the uncorrected picture (Dolby Vision's, above all)
  // or the turn the track's matrix already gives; HDR10's goes back in
  // through x265.
  final finish =
      'sidedata=mode=delete,'
      'setparams=range=tv:color_primaries=${info.primaries}:'
      'color_trc=${info.trc}:colorspace=${info.matrix}[out]';
  // ffmpeg would go on writing frames for as long as the tables or the
  // overlay outlast the video. Both are held on their last picture for ever
  // instead, and the video ends them. The tables not by `tpad`: ffmpeg 4.4's
  // has no floating point, and the whole numbers it would make of them clip
  // at 1, short of what a correction that brightens needs.
  const held = 'tpad=stop=-1:stop_mode=clone';
  final heldTable = 'loop=loop=-1:size=1:start=${tables.count}';
  final corrected =
      '[1:v]$heldTable[tables];'
      '[0:${info.videoIndex}]'
      'scale=w=${size.width}:h=${size.height}:'
      'in_color_matrix=${info.swsMatrix}:'
      'in_range=${info.fullRange ? 'pc' : 'tv'}:out_range=pc:$exact,'
      'format=gbrpf32le,${tables.before}null[frame];'
      '[frame][tables]haldclut=shortest=1${tables.after},$toVideo,format=$pixels';
  if (overlay == null) return '$corrected,$finish';

  final at = _storedCorner(overlay.area, size, turn);
  final turned = _unturn(turn);
  return '$corrected[video];'
      '[2:v]${turned.isEmpty ? '' : '$turned,'}'
      '${tables.overlayMap.isEmpty ? '' : 'format=rgba64le,${tables.overlayMap},'}'
      '$toVideo,format=${info.tenBit ? 'yuva420p10le' : 'yuva420p'},$held[overlay];'
      '[video][overlay]overlay=x=${at.x}:y=${at.y}:shortest=1:'
      'format=${info.tenBit ? 'yuv420p10' : 'yuv420'},$finish';
}

/// The filter that takes a displayed picture back to how the track, turned
/// by [turn], stores it; empty when it is stored upright.
String _unturn(List<double> turn) {
  final [a, b, c, d] = turn;
  if (a.abs() >= b.abs()) {
    return [if (a < 0) 'hflip', if (d < 0) 'vflip'].join(',');
  }
  return 'transpose=${switch ((b > 0, c > 0)) {
    (true, true) => 0,
    (false, true) => 1,
    (true, false) => 2,
    (false, false) => 3,
  }}';
}

/// Where [area] of the displayed frame has its top left corner in the
/// stored one of [size].
({int x, int y}) _storedCorner(
  OverlayArea area,
  ({int width, int height}) size,
  List<double> turn,
) {
  final [a, b, c, d] = turn;
  if (a.abs() >= b.abs()) {
    return (
      x: a < 0 ? size.width - area.left - area.width : area.left,
      y: d < 0 ? size.height - area.top - area.height : area.top,
    );
  }
  return (
    x: b < 0 ? size.width - area.top - area.height : area.top,
    y: c < 0 ? size.height - area.left - area.width : area.left,
  );
}
