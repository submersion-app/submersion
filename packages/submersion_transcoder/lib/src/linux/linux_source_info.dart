import 'dart:convert';

import 'package:submersion_transcoder/src/color_math.dart';

/// One audio track the copy keeps: as it is where MP4 holds its codec
/// ([copy]), otherwise re-encoded to AAC.
class LinuxAudioTrack {
  const LinuxAudioTrack({
    required this.index,
    required this.copy,
    required this.channels,
  });

  /// ffmpeg's stream index in the source.
  final int index;
  final bool copy;
  final int channels;
}

/// What the Linux colour encoder (issue #3606) needs to know about a clip,
/// from ffprobe.
class LinuxSourceInfo {
  const LinuxSourceInfo({
    required this.videoIndex,
    required this.width,
    required this.height,
    required this.isH264,
    required this.tenBit,
    required this.transfer,
    required this.fullRange,
    required this.primaries,
    required this.trc,
    required this.matrix,
    required this.videoBitrate,
    required this.startMs,
    this.clockStartUs = 0,
    required this.durationMs,
    required this.timescale,
    required this.audio,
    required this.lostAllAudio,
    this.rotation = 0,
  });

  /// ffmpeg's stream index of the video.
  final int videoIndex;

  /// The stored size, before any rotation.
  final int width;
  final int height;
  final bool isH264;

  /// More than eight bits a channel, or HDR.
  final bool tenBit;
  final SignalTransfer transfer;
  final bool fullRange;

  /// The copy's colour tags, by ffmpeg's names.
  final String primaries;
  final String trc;
  final String matrix;

  /// Bits a second; 0 when unknown.
  final int videoBitrate;

  /// When the first frame is shown, and how long the clip runs.
  final int startMs;
  final int durationMs;

  /// What the file's clock says when the clip starts, in microseconds. Zero
  /// for MP4, whose clock is the clip's own; a Matroska file cut from a
  /// longer one may go on counting from there, and players show it from zero.
  final int clockStartUs;

  /// Ticks a second for the copy's frame times.
  final int timescale;
  final List<LinuxAudioTrack> audio;

  /// The clip has sound, and ffmpeg can read none of it.
  final bool lostAllAudio;

  /// The quarter turns the video is shown with, in degrees counterclockwise:
  /// 0, 90, 180 or -90.
  final int rotation;

  /// H.264 stays H.264; ten-bit H.264, which few players show, and every
  /// other codec become HEVC, as on the other platforms.
  bool get copiesAsH264 => isH264 && !tenBit;

  /// [matrix] by the scaler's name for it.
  String get swsMatrix => switch (matrix) {
    'bt2020nc' => 'bt2020',
    'bt470bg' => 'bt470',
    _ => matrix,
  };
}

/// The audio codecs copied into MP4 as they are.
const _mp4Audio = {'aac', 'mp3', 'ac3', 'eac3', 'alac'};

/// The tag values both ffmpeg and x265 take.
const _primaries = {
  'bt709', 'bt470m', 'bt470bg', 'smpte170m', 'smpte240m', //
  'bt2020', 'smpte431', 'smpte432',
};
const _transfers = {
  'bt709', 'bt470m', 'bt470bg', 'smpte170m', 'smpte240m', //
  'iec61966-2-1', 'bt2020-10', 'bt2020-12', 'smpte2084', 'arib-std-b67',
};
const _matrices = {'bt709', 'bt470bg', 'smpte170m', 'smpte240m', 'bt2020nc'};

/// Reads `ffprobe -print_format json -show_format -show_streams`. Null when
/// it is not that, or has no video of a known size. A picture attached to
/// the clip (cover art, a camera's thumbnail) is not its video.
LinuxSourceInfo? parseLinuxSourceInfo(String json) {
  final root = _decode(json);
  final streams = _maps(root?['streams']);
  final video = streams
      .where((s) => s['codec_type'] == 'video' && !_isPicture(s))
      .firstOrNull;
  final index = video?['index'];
  final width = video?['width'];
  final height = video?['height'];
  if (video == null || index is! int || width is! int || height is! int) {
    return null;
  }
  final format = root?['format'];
  final container = format is Map<String, dynamic>
      ? format
      : const <String, dynamic>{};

  final pixels = '${video['pix_fmt']}';
  final transfer = switch (video['color_transfer']) {
    'smpte2084' => SignalTransfer.pq,
    'arib-std-b67' => SignalTransfer.hlg,
    _ => SignalTransfer.sdr,
  };
  final hdr = transfer != SignalTransfer.sdr;
  final space = video['color_space'] == 'bt2020c'
      ? 'bt2020nc'
      : video['color_space'];
  final sound = streams.where((s) => s['codec_type'] == 'audio');
  final audio = [
    for (final s in sound)
      if (s['index'] case final int index when _readable(s['codec_name']))
        LinuxAudioTrack(
          index: index,
          copy: _fitsMp4(s),
          channels: s['channels'] is int ? s['channels'] as int : 2,
        ),
  ];
  // MP4 and QuickTime name themselves "mov,mp4,m4a,3gp,3g2,mj2".
  final clockStartUs = '${container['format_name']}'.contains('mp4')
      ? 0
      : _microseconds(container['start_time']) ?? 0;
  return LinuxSourceInfo(
    videoIndex: index,
    width: width,
    height: height,
    isH264: video['codec_name'] == 'h264',
    tenBit: hdr || RegExp(r'(9|10|12|14|16)(le|be)$').hasMatch(pixels),
    transfer: transfer,
    fullRange: video['color_range'] == 'pc' || pixels.startsWith('yuvj'),
    primaries: _known(
      video['color_primaries'],
      _primaries,
      hdr ? 'bt2020' : 'bt709',
    ),
    trc: _known(video['color_transfer'], _transfers, 'bt709'),
    // An untagged clip is read as players and the other platforms read it:
    // BT.2020 for HDR, BT.601 below HD, BT.709 otherwise.
    matrix: _known(
      space,
      _matrices,
      hdr
          ? 'bt2020nc'
          : height < 720
          ? 'smpte170m'
          : 'bt709',
    ),
    videoBitrate:
        _positive(video['bit_rate']) ?? _positive(container['bit_rate']) ?? 0,
    startMs:
        (((_microseconds(video['start_time']) ?? clockStartUs) - clockStartUs) /
                1000)
            .round(),
    clockStartUs: clockStartUs,
    durationMs:
        _milliseconds(video['duration']) ??
        _milliseconds(container['duration']) ??
        0,
    timescale: _timescale(video['time_base']),
    audio: audio,
    lostAllAudio: sound.isNotEmpty && audio.isEmpty,
    rotation: _rotation(video),
  );
}

/// An HDR10 clip's mastering display and light levels, as x265 takes them.
typedef Hdr10Metadata = ({String? masterDisplay, String? maxCll});

/// Reads them from the first frame `ffprobe -show_frames` printed.
Hdr10Metadata parseHdr10Metadata(String json) {
  final frame = _maps(_decode(json)?['frames']).firstOrNull;
  String? display;
  String? light;
  for (final side in _maps(frame?['side_data_list'])) {
    switch (side['side_data_type']) {
      case 'Mastering display metadata':
        display = _masterDisplay(side);
      case 'Content light level metadata':
        final content = side['max_content'], average = side['max_average'];
        if (content is int && average is int) light = '$content,$average';
    }
  }
  return (masterDisplay: display, maxCll: light);
}

String? _masterDisplay(Map<String, dynamic> side) {
  // Chromaticities in steps of 0.00002, luminance in 0.0001 cd/m2.
  int? units(String key, int perUnit) {
    final parts = '${side[key]}'.split('/').map(int.tryParse).toList();
    final over = parts.first, under = parts.last;
    if (parts.length != 2 || over == null || under == null || under == 0) {
      return null;
    }
    return (over * perUnit / under).round();
  }

  String? pair(String name, int? a, int? b) =>
      a == null || b == null ? null : '$name($a,$b)';
  String? point(String name, String key) =>
      pair(name, units('${key}_x', 50000), units('${key}_y', 50000));

  final parts = [
    point('G', 'green'),
    point('B', 'blue'),
    point('R', 'red'),
    point('WP', 'white_point'),
    pair('L', units('max_luminance', 10000), units('min_luminance', 10000)),
  ];
  return parts.contains(null) ? null : parts.join();
}

Map<String, dynamic>? _decode(String json) {
  try {
    final decoded = jsonDecode(json);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}

List<Map<String, dynamic>> _maps(Object? list) =>
    list is List ? list.whereType<Map<String, dynamic>>().toList() : const [];

bool _isPicture(Map<String, dynamic> stream) {
  final disposition = stream['disposition'];
  return disposition is Map && disposition['attached_pic'] == 1;
}

/// Whether ffmpeg writes the track into MP4 as it is. MP3 under 16 kHz it
/// refuses, and the whole copy with it.
bool _fitsMp4(Map<String, dynamic> sound) {
  final codec = sound['codec_name'];
  final rate = _positive(sound['sample_rate']);
  return _mp4Audio.contains(codec) &&
      !(codec == 'mp3' && rate != null && rate < 16000);
}

bool _readable(Object? codec) =>
    codec is String && codec != 'none' && codec != 'unknown';

String _known(Object? tag, Set<String> known, String otherwise) =>
    known.contains(tag) ? tag! as String : otherwise;

int? _positive(Object? value) {
  final n = int.tryParse('$value');
  return n == null || n <= 0 ? null : n;
}

int? _microseconds(Object? seconds) {
  final s = double.tryParse('$seconds');
  return s == null || !s.isFinite ? null : (s * 1000000).round();
}

int? _milliseconds(Object? seconds) => switch (_microseconds(seconds)) {
  final us? => (us / 1000).round(),
  null => null,
};

int _rotation(Map<String, dynamic> video) {
  final degrees = _maps(video['side_data_list'])
      .map((side) => double.tryParse('${side['rotation']}'))
      .whereType<double>()
      .where((d) => d.isFinite)
      .firstOrNull;
  if (degrees == null || degrees % 90 != 0) return 0;
  final turned = degrees.round() % 360;
  return turned == 270 ? -90 : turned;
}

/// The source's own ticks where they are fine enough to hold any frame time
/// and coarse enough for every encoder, otherwise 90000 a second.
int _timescale(Object? timeBase) {
  final parts = '$timeBase'.split('/');
  final ticks = parts.length == 2 && parts.first == '1'
      ? int.tryParse(parts.last)
      : null;
  return ticks == null || ticks < 600 || ticks > 240000 ? 90000 : ticks;
}
