import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

/// A video stream as `ffprobe -show_streams` prints it, with [changes].
Map<String, Object?> _video([Map<String, Object?> changes = const {}]) => {
  'index': 0,
  'codec_type': 'video',
  'codec_name': 'h264',
  'width': 1920,
  'height': 1080,
  'pix_fmt': 'yuv420p',
  'color_range': 'tv',
  'color_space': 'bt709',
  'color_transfer': 'bt709',
  'color_primaries': 'bt709',
  'time_base': '1/15360',
  'start_time': '0.000000',
  'duration': '10.0',
  'bit_rate': '20000000',
  'disposition': {'attached_pic': 0},
  ...changes,
};

Map<String, Object?> _audio(int index, String? codec, {int channels = 2}) => {
  'index': index,
  'codec_type': 'audio',
  'codec_name': ?codec,
  'channels': channels,
};

LinuxSourceInfo? _parse(
  List<Map<String, Object?>> streams, {
  Map<String, Object?> format = const {'duration': '10.5', 'bit_rate': '9'},
}) => parseLinuxSourceInfo(jsonEncode({'streams': streams, 'format': format}));

/// What ffprobe says about a clip, read for the Linux colour encoder (issue
/// #3606).
void main() {
  test('an 8-bit H.264 clip stays H.264, with its tags', () {
    final info = _parse([_video()])!;
    expect(info.videoIndex, 0);
    expect((info.width, info.height), (1920, 1080));
    expect(info.copiesAsH264, isTrue);
    expect(info.tenBit, isFalse);
    expect(info.transfer, SignalTransfer.sdr);
    expect(info.fullRange, isFalse);
    expect(info.swsMatrix, 'bt709');
    expect(
      (info.primaries, info.trc, info.matrix),
      ('bt709', 'bt709', 'bt709'),
    );
    expect(info.videoBitrate, 20000000);
    expect(info.timescale, 15360);
    expect(info.startMs, 0);
    expect(info.durationMs, 10000);
  });

  test('HLG and PQ are HDR, ten-bit and HEVC', () {
    for (final (trc, transfer) in [
      ('arib-std-b67', SignalTransfer.hlg),
      ('smpte2084', SignalTransfer.pq),
    ]) {
      final info = _parse([
        _video({
          'codec_name': 'hevc',
          'pix_fmt': 'yuv420p10le',
          'color_space': 'bt2020nc',
          'color_transfer': trc,
          'color_primaries': 'bt2020',
        }),
      ])!;
      expect(info.transfer, transfer);
      expect(info.tenBit, isTrue);
      expect(info.copiesAsH264, isFalse);
      expect(info.swsMatrix, 'bt2020');
      expect(info.matrix, 'bt2020nc');
      expect(info.trc, trc);
    }
  });

  test('10-bit H.264 becomes HEVC, and NV12 is not ten bits', () {
    expect(
      _parse([
        _video({'pix_fmt': 'yuv422p10le'}),
      ])!.copiesAsH264,
      isFalse,
    );
    expect(
      _parse([
        _video({'pix_fmt': 'nv12'}),
      ])!.tenBit,
      isFalse,
    );
  });

  test('a clip without colour tags reads as BT.709', () {
    final info = _parse([
      _video({
        'color_range': null,
        'color_space': null,
        'color_transfer': null,
        'color_primaries': 'unknown',
      }),
    ])!;
    expect(info.swsMatrix, 'bt709');
    expect(
      (info.primaries, info.trc, info.matrix),
      ('bt709', 'bt709', 'bt709'),
    );
  });

  test('below HD, one without them has the BT.601 matrix', () {
    LinuxSourceInfo untagged(int height, [String? transfer]) => _parse([
      _video({
        'width': height * 16 ~/ 9,
        'height': height,
        'color_space': 'unknown',
        'color_transfer': transfer,
        'color_primaries': 'unknown',
      }),
    ])!;
    expect(untagged(480).matrix, 'smpte170m');
    expect(untagged(480).swsMatrix, 'smpte170m');
    expect(untagged(718).matrix, 'smpte170m');
    expect(untagged(720).matrix, 'bt709');
    // HDR is BT.2020 at any size.
    expect(untagged(480, 'smpte2084').matrix, 'bt2020nc');
    // A tag is believed.
    expect(
      _parse([
        _video({'height': 480}),
      ])!.matrix,
      'bt709',
    );
  });

  test('MP3 too slow for MP4 is re-encoded', () {
    bool copied(String? rate, {String codec = 'mp3'}) => _parse([
      _video(),
      {..._audio(1, codec), 'sample_rate': ?rate},
    ])!.audio.single.copy;
    expect(copied('11025'), isFalse);
    expect(copied('16000'), isTrue);
    expect(copied('44100'), isTrue);
    expect(copied('8000', codec: 'aac'), isTrue);
    // Nothing says it is slow.
    expect(copied(null), isTrue);
  });

  test('BT.601 tags, Display P3 and full range are kept', () {
    final sd = _parse([
      _video({
        'color_space': 'smpte170m',
        'color_primaries': 'bt470bg',
        'color_range': 'pc',
      }),
    ])!;
    expect(sd.swsMatrix, 'smpte170m');
    expect((sd.primaries, sd.matrix), ('bt470bg', 'smpte170m'));
    expect(sd.fullRange, isTrue);
    expect(
      _parse([
        _video({'color_primaries': 'smpte432'}),
      ])!.primaries,
      'smpte432',
    );
  });

  test('the old full-range JPEG formats are full range without a tag', () {
    expect(
      _parse([
        _video({'pix_fmt': 'yuvj420p', 'color_range': null}),
      ])!.fullRange,
      isTrue,
    );
  });

  test('a cover picture or thumbnail before the video is passed over', () {
    final info = _parse([
      _video({
        'codec_name': 'mjpeg',
        'width': 160,
        'disposition': {'attached_pic': 1},
      }),
      _video({'index': 3}),
    ])!;
    expect(info.videoIndex, 3);
    expect(info.width, 1920);
  });

  test('audio MP4 holds is copied, the rest is re-encoded', () {
    final info = _parse([
      _video(),
      _audio(1, 'aac'),
      _audio(2, 'pcm_s16le', channels: 1),
    ])!;
    expect(info.audio.map((a) => (a.index, a.copy, a.channels)), [
      (1, true, 2),
      (2, false, 1),
    ]);
    expect(info.lostAllAudio, isFalse);
  });

  test('a track ffmpeg cannot read is left out beside another', () {
    final info = _parse([_video(), _audio(1, 'aac'), _audio(2, null)])!;
    expect(info.audio.map((a) => a.index), [1]);
    expect(info.lostAllAudio, isFalse);
  });

  test('a clip whose only audio cannot be read says so', () {
    expect(_parse([_video(), _audio(1, 'unknown')])!.lostAllAudio, isTrue);
    expect(_parse([_video()])!.lostAllAudio, isFalse);
  });

  test('a late start, and a length only the container has', () {
    final info = _parse(
      [
        _video({'start_time': '1.500000', 'duration': null, 'bit_rate': null}),
      ],
      format: const {'duration': '12.5', 'bit_rate': '8000000'},
    )!;
    expect(info.startMs, 1500);
    expect(info.durationMs, 12500);
    expect(info.videoBitrate, 8000000);
  });

  test('only MP4 keeps a clock that starts late', () {
    LinuxSourceInfo late(String format) => _parse(
      [
        _video({'start_time': '5.200000'}),
      ],
      format: {
        'format_name': format,
        'start_time': '5.000000',
        'duration': '10',
      },
    )!;
    final mp4 = late('mov,mp4,m4a,3gp,3g2,mj2');
    expect((mp4.clockStartUs, mp4.startMs), (0, 5200));
    // Players show these from zero, whatever their clock says.
    final mkv = late('matroska,webm');
    expect((mkv.clockStartUs, mkv.startMs), (5000000, 200));
  });

  test('a quarter turn is read from the display matrix', () {
    int turned(Object? rotation) => _parse([
      _video({
        'side_data_list': [
          {'side_data_type': 'Display Matrix', 'rotation': rotation},
        ],
      }),
    ])!.rotation;
    expect([90, -90, 180, 0].map(turned), [90, -90, 180, 0]);
    expect(turned(-180), 180);
    expect(turned(270), -90);
    // Not one a stored frame can be turned back by.
    expect(turned(30), 0);
    expect(turned('nan'), 0);
    expect(_parse([_video()])!.rotation, 0);
  });

  test('an odd time base falls back to one every encoder takes', () {
    for (final base in ['1/10000000', '1001/30000', '1/30', null]) {
      expect(
        _parse([
          _video({'time_base': base}),
        ])!.timescale,
        90000,
        reason: '$base',
      );
    }
  });

  test('junk, or no video, is nothing', () {
    expect(parseLinuxSourceInfo('not json'), isNull);
    expect(parseLinuxSourceInfo('[]'), isNull);
    expect(_parse([_audio(0, 'aac')]), isNull);
    expect(
      _parse([
        _video({'width': null}),
      ]),
      isNull,
    );
  });

  group('HDR10 mastering data', () {
    final side = [
      {
        'side_data_type': 'Mastering display metadata',
        'red_x': '34000/50000',
        'red_y': '16000/50000',
        'green_x': '13250/50000',
        'green_y': '34500/50000',
        'blue_x': '7500/50000',
        'blue_y': '3000/50000',
        'white_point_x': '15635/50000',
        'white_point_y': '16450/50000',
        'min_luminance': '1/10000',
        'max_luminance': '10000000/10000',
      },
      {
        'side_data_type': 'Content light level metadata',
        'max_content': 1000,
        'max_average': 400,
      },
    ];

    test('is read from a frame, in the form x265 takes', () {
      final hdr10 = parseHdr10Metadata(
        jsonEncode({
          'frames': [
            {'side_data_list': side},
          ],
        }),
      );
      expect(
        hdr10.masterDisplay,
        'G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)'
        'L(10000000,1)',
      );
      expect(hdr10.maxCll, '1000,400');
    });

    test('is absent from a clip without any, or with a broken one', () {
      for (final json in [
        '{"frames":[{}]}',
        'nope',
        jsonEncode({
          'frames': [
            {
              'side_data_list': [
                {'side_data_type': 'Mastering display metadata', 'red_x': '1'},
              ],
            },
          ],
        }),
      ]) {
        final hdr10 = parseHdr10Metadata(json);
        expect(hdr10.masterDisplay, isNull);
        expect(hdr10.maxCll, isNull);
      }
    });
  });
}
