import 'package:flutter_test/flutter_test.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

const _sdrTables = LinuxColorTables(
  count: 51,
  before: '',
  after: '',
  overlayMap: '',
);

LinuxSourceInfo _info({
  int width = 3840,
  int height = 2160,
  bool isH264 = true,
  bool tenBit = false,
  SignalTransfer transfer = SignalTransfer.sdr,
  bool fullRange = false,
  int videoBitrate = 50000000,
  int videoIndex = 0,
  int clockStartUs = 0,
  String trc = 'bt709',
  List<LinuxAudioTrack> audio = const [],
}) => LinuxSourceInfo(
  videoIndex: videoIndex,
  width: width,
  height: height,
  isH264: isH264,
  tenBit: tenBit,
  transfer: transfer,
  fullRange: fullRange,
  primaries: 'bt709',
  trc: trc,
  matrix: 'bt709',
  videoBitrate: videoBitrate,
  startMs: 0,
  clockStartUs: clockStartUs,
  durationMs: 1000,
  timescale: 30000,
  audio: audio,
  lostAllAudio: false,
);

/// The ffmpeg command of the Linux colour encoder (issue #3606).
void main() {
  List<String> arguments({
    LinuxSourceInfo? info,
    LinuxColorTables tables = _sdrTables,
    Hdr10Metadata hdr10 = (masterDisplay: null, maxCll: null),
    String? location,
    LinuxOverlayInput? overlay,
    List<double> turn = const [1, 0, 0, 1],
    int? shortSide,
  }) {
    final source = info ?? _info();
    return linuxColorArguments(
      source: "/dives/it's, 50%: [a];b/in.mp4",
      output: '/tmp/out.mp4.tmp',
      info: source,
      tables: tables,
      size: linuxStoredSize(source, shortSide: shortSide),
      frameTimes: const ['-fps_mode', 'passthrough'],
      hdr10: hdr10,
      location: location,
      overlay: overlay,
      turn: turn,
    );
  }

  /// The value after [option].
  String? value(List<String> args, String option) {
    final at = args.indexOf(option);
    return at < 0 ? null : args[at + 1];
  }

  test('no path reaches the filters, whatever the folder is called', () {
    final args = arguments();
    expect(args, contains("/dives/it's, 50%: [a];b/in.mp4"));
    expect(value(args, '-filter_complex'), isNot(contains('/dives')));
    expect(args.last, '/tmp/out.mp4.tmp');
    expect(args, contains('hald.raw'));
  });

  test('H.264 stays H.264; anything else is HEVC tagged for Apple', () {
    expect(value(arguments(), '-c:v'), 'libx264');
    final hevc = arguments(info: _info(isH264: false));
    expect(value(hevc, '-c:v'), 'libx265');
    expect(value(hevc, '-tag:v'), 'hvc1');
    expect(value(arguments(info: _info(tenBit: true)), '-c:v'), 'libx265');
  });

  test('ten bits stay ten, eight stay eight', () {
    expect(
      value(arguments(), '-filter_complex'),
      contains('format=yuv420p,sidedata'),
    );
    expect(
      value(
        arguments(info: _info(isH264: false, tenBit: true)),
        '-filter_complex',
      ),
      contains('format=yuv420p10le,sidedata'),
    );
  });

  test('frame times are left alone', () {
    final args = arguments();
    expect(args, contains('-copyts'));
    expect(value(args, '-enc_time_base'), '1:30000');
    expect(value(args, '-video_track_timescale'), '30000');
    expect(value(args, '-fps_mode'), 'passthrough');
    expect(args, isNot(contains('-r')));
  });

  test('a clock that starts late is set back, for the source alone', () {
    final args = arguments(info: _info(clockStartUs: 5000250));
    final at = args.indexOf('-itsoffset');
    expect(args.sublist(at, at + 3), ['-itsoffset', '-5.000250', '-i']);
    expect('-itsoffset'.allMatches(args.join(' ')), hasLength(1));
    expect(arguments(), isNot(contains('-itsoffset')));
  });

  test('a curve is named as every ffmpeg takes it', () {
    // Before 7, -color_trc does not know the names ffprobe prints for these.
    for (final (trc, option) in [
      ('bt470m', 'gamma22'),
      ('bt470bg', 'gamma28'),
      ('smpte170m', 'smpte170m'),
    ]) {
      final args = arguments(info: _info(trc: trc));
      expect(value(args, '-color_trc'), option);
      expect(value(args, '-filter_complex'), contains('color_trc=$trc'));
    }
  });

  test('a rotation is a matrix that keeps the picture in the frame', () {
    const size = (width: 320, height: 240);
    expect(linuxTurnMatrix(0, size), isNull);
    for (final (degrees, corner) in [
      // Where the stored top left corner is displayed.
      (90, (0, 320)),
      (-90, (240, 0)),
      (180, (320, 240)),
    ]) {
      final m = linuxTurnMatrix(degrees, size)!;
      expect(m, hasLength(9));
      expect((m[6] / 65536, m[7] / 65536), corner, reason: '$degrees');
      // The opposite one lands inside too.
      final x = (m[0] * 320 + m[3] * 240 + m[6]) / 65536;
      final y = (m[1] * 320 + m[4] * 240 + m[7]) / 65536;
      expect(x, inInclusiveRange(0, 320), reason: '$degrees');
      expect(y, inInclusiveRange(0, 320), reason: '$degrees');
    }
  });

  test('the option for that goes by the name the ffmpeg there has', () {
    const old =
        'Advanced options:\n'
        '-vsync              video sync method\n';
    const now =
        'Advanced Video options:\n'
        '-fps_mode[:<stream_spec>]  set framerate mode\n';
    // 5.1 and 6 know both, and warn about the old one.
    const both = '-vsync  deprecated, use -fps_mode\n$now';
    expect(linuxFrameTimesArguments(old), ['-vsync', 'passthrough']);
    expect(linuxFrameTimesArguments(now), ['-fps_mode', 'passthrough']);
    expect(linuxFrameTimesArguments(both), ['-fps_mode', 'passthrough']);
  });

  test('the video is picked by its index, and read in its own range', () {
    final filters = value(
      arguments(info: _info(videoIndex: 2, fullRange: true)),
      '-filter_complex',
    )!;
    expect(filters, contains(';[0:2]scale='));
    expect(filters, contains('in_range=pc'));
    expect(filters, contains('range=tv:color_primaries'));
  });

  test('HDR runs its curves either side of the changing table', () {
    final filters = value(
      arguments(
        info: _info(isH264: false, tenBit: true, transfer: SignalTransfer.pq),
        tables: const LinuxColorTables(
          count: 1,
          before: 'in1,in2,',
          after: ',out1,out2',
          overlayMap: '',
        ),
      ),
      '-filter_complex',
    )!;
    expect(
      filters,
      matches(
        RegExp(r'in1,in2,.*haldclut=shortest=1,out1,out2,scale=.*yuv420p10le'),
      ),
    );
  });

  test("HDR10's display and light levels go back in through x265", () {
    final pq = _info(isH264: false, tenBit: true, transfer: SignalTransfer.pq);
    expect(
      value(
        arguments(
          info: pq,
          hdr10: (masterDisplay: 'G(1,2)', maxCll: '1000,400'),
        ),
        '-x265-params',
      ),
      'log-level=error:hdr10=1:master-display=G(1,2):max-cll=1000,400',
    );
    expect(
      value(arguments(info: pq), '-x265-params'),
      'log-level=error:hdr10=1',
    );
  });

  test('the video alone says when the copy ends', () {
    final filters = value(
      arguments(
        overlay: (area: (left: 0, top: 0, width: 8, height: 8), rate: 10),
      ),
      '-filter_complex',
    )!;
    // Not tpad for the tables: ffmpeg 4.4's knows no floating point, and
    // the whole numbers they would become end at 1.
    expect(filters, startsWith('[1:v]loop=loop=-1:size=1:start=51[tables];'));
    expect('tpad=stop=-1'.allMatches(filters), hasLength(1));
    expect('shortest=1'.allMatches(filters), hasLength(2));
  });

  test('the bitrate is capped, so a short busy clip is not half again', () {
    final args = arguments(info: _info(videoBitrate: 20000000));
    expect(value(args, '-b:v'), '20000000');
    expect(value(args, '-maxrate'), '30000000');
    expect(value(args, '-bufsize'), '40000000');
  });

  test('each sound track is copied or made AAC, in order', () {
    final args = arguments(
      info: _info(
        audio: const [
          LinuxAudioTrack(index: 1, copy: true, channels: 2),
          LinuxAudioTrack(index: 4, copy: false, channels: 6),
        ],
      ),
    );
    expect(args.join(' '), contains('-map [out] -map 0:1 -map 0:4'));
    expect(value(args, '-c:a:0'), 'copy');
    expect(value(args, '-c:a:1'), 'aac');
    expect(value(args, '-b:a:1'), '576k');
  });

  test('the place is written, and nothing else of the metadata', () {
    final args = arguments(location: '+20.5000-087.0000/');
    expect(value(args, '-map_metadata'), '-1');
    expect(value(args, '-metadata'), 'location=+20.5000-087.0000/');
    expect(arguments(), isNot(contains('-metadata')));
  });

  group('the bitrate', () {
    int rate(int source, {int? shortSide}) {
      final info = _info(videoBitrate: source);
      return linuxCopyBitrate(
        info,
        linuxStoredSize(info, shortSide: shortSide),
      );
    }

    test("is the source's, held between 4 and 100 Mbit/s", () {
      expect(rate(50000000), 50000000);
      expect(rate(0), 4000000);
      expect(rate(400000000), 100000000);
    });

    test('goes down with the pixels, to what keeps the copy clean', () {
      expect(rate(80000000, shortSide: 1080), 20000000);
      expect(rate(10000000, shortSide: 1080), 5000000);
      expect(rate(10000000, shortSide: 720), 2500000);
      expect(rate(4000000, shortSide: 1080), 4000000);
    });

    test('is not cut for a source an odd pixel over', () {
      final info = _info(width: 1921, height: 1081, videoBitrate: 20000000);
      expect(linuxCopyBitrate(info, linuxStoredSize(info)), 20000000);
    });
  });

  test('the copy is brought down to the short side, and always even', () {
    expect(linuxStoredSize(_info(), shortSide: 1080), (
      width: 1920,
      height: 1080,
    ));
    expect(linuxStoredSize(_info(width: 1921, height: 1081)), (
      width: 1920,
      height: 1080,
    ));
  });

  group('an overlay', () {
    const input = (
      area: (left: 100, top: 40, width: 200, height: 60),
      rate: 10,
    );

    String filters(
      List<double> turn, {
      LinuxColorTables tables = _sdrTables,
      bool hdr = false,
    }) => value(
      arguments(
        info: _info(
          width: 1920,
          height: 1080,
          isH264: !hdr,
          tenBit: hdr,
          transfer: hdr ? SignalTransfer.pq : SignalTransfer.sdr,
        ),
        tables: tables,
        overlay: input,
        turn: turn,
      ),
      '-filter_complex',
    )!;

    test('comes in on standard input, which is otherwise shut', () {
      final args = arguments(overlay: input);
      expect(args.join(' '), contains('-video_size 200x60 -framerate 10'));
      expect(args, contains('pipe:0'));
      expect(args, isNot(contains('-nostdin')));
      expect(arguments(), contains('-nostdin'));
    });

    test('is put on the stored frame however the track is turned', () {
      // The corner of the displayed area's stored counterpart, by hand: a
      // quarter turn shows a 1920x1080 frame as 1080x1920.
      final cases = {
        'upright': ([1.0, 0.0, 0.0, 1.0], '', 'x=100:y=40'),
        'quarter clockwise': (
          [0.0, 1.0, -1.0, 0.0],
          'transpose=2',
          'x=40:y=${1080 - 100 - 200}',
        ),
        'half': (
          [-1.0, 0.0, 0.0, -1.0],
          'hflip,vflip',
          'x=${1920 - 100 - 200}:y=${1080 - 40 - 60}',
        ),
        'quarter back': (
          [0.0, -1.0, 1.0, 0.0],
          'transpose=1',
          'x=${1920 - 40 - 60}:y=100',
        ),
        'mirrored': ([-1.0, 0.0, 0.0, 1.0], 'hflip', 'x=1620:y=40'),
      };
      cases.forEach((name, expected) {
        final (turn, turned, corner) = expected;
        final graph = filters(turn);
        expect(
          graph,
          contains('[2:v]${turned.isEmpty ? '' : '$turned,'}scale='),
          reason: name,
        );
        expect(
          graph,
          contains('overlay=$corner:shortest=1:format=yuv420,'),
          reason: name,
        );
      });
    });

    test("takes HDR's colours first, in enough bits", () {
      final graph = filters(
        const [1, 0, 0, 1],
        hdr: true,
        tables: const LinuxColorTables(
          count: 1,
          before: '',
          after: '',
          overlayMap: 'lut3d=file=overlay.cube',
        ),
      );
      expect(
        graph,
        contains('[2:v]format=rgba64le,lut3d=file=overlay.cube,scale='),
      );
      expect(graph, contains('yuva420p10le'));
      expect(graph, contains('format=yuv420p10,'));
    });
  });
}
