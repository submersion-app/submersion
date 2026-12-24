import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'harness.dart';

/// Clips the Linux encoder (issue #3606) meets that the shared cases do not
/// have, encoded and checked on the system's ffmpeg. Part of
/// `scripts/testing/run_color_encode_it.sh linux`.
void main() {
  late String ffmpeg;
  late String ffprobe;
  late Directory dir;

  setUpAll(() async {
    ffmpeg = (await which('ffmpeg'))!;
    ffprobe = (await which('ffprobe'))!;
  });

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('linux_inputs');
    addTearDown(() => temp.delete(recursive: true));
    // Every character ffmpeg's filter syntax gives a meaning to.
    dir = await Directory(p.join(temp.path, "it's [a], b; 50%: c")).create();
  });

  Future<File> make(String name, List<String> arguments) async {
    final file = File(p.join(dir.path, name));
    final made = await Process.run(ffmpeg, [
      ...['-y', '-v', 'error'],
      ...arguments,
      file.path,
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    return file;
  }

  Future<File> encode(File source, {OverlayTimeline? overlay}) async {
    final copy = File(p.join(dir.path, 'copy.mp4'));
    await LinuxFfmpegColorEncoder().encodeWithColor(
      source: source,
      output: copy,
      timeline: testTimeline,
      overlay: overlay,
    );
    return copy;
  }

  Future<List<Map<String, dynamic>>> streams(File file) async {
    final result = await Process.run(ffprobe, [
      ...['-v', 'error', '-of', 'json', '-show_streams'],
      file.path,
    ]);
    final json = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    return (json['streams'] as List).cast<Map<String, dynamic>>();
  }

  Future<List<double>> times(File file, String stream) async {
    final result = await Process.run(ffprobe, [
      ...['-v', 'error', '-of', 'csv=p=0', '-select_streams', stream],
      ...['-show_entries', 'packet=pts_time'],
      file.path,
    ]);
    return LineSplitter.split(result.stdout as String)
        .map((line) => double.tryParse(line.replaceAll(',', '').trim()))
        .whereType<double>()
        .toList()
      ..sort();
  }

  const picture = ['-f', 'lavfi', '-i', 'testsrc2=s=320x240:d=2:r=60'];
  const tone = ['-f', 'lavfi', '-i', 'sine=duration=2'];
  const h264 = ['-c:v', 'libx264', '-pix_fmt', 'yuv420p'];

  test('every frame of a variable-rate clip keeps its time', () async {
    final source = await make('vfr.mp4', [
      ...picture,
      ...tone,
      // Sixty a second, then twenty, then a gap.
      ...[
        '-vf',
        r"select='lt(t,0.5)+gte(t,0.5)*lt(t,1)*not(mod(n,3))+gt(t,1.7)'",
      ],
      ...linuxFrameTimesArguments(await ffmpegHelp(ffmpeg)),
      ...['-enc_time_base', '1:600'],
      ...h264,
      ...['-c:a', 'aac'],
    ]);
    final want = await times(source, 'v:0');
    expect(want.length, inInclusiveRange(40, 80));
    final copy = await encode(source);
    final got = await times(copy, 'v:0');
    expect(got, hasLength(want.length));
    for (var i = 0; i < want.length; i++) {
      expect(got[i], closeTo(want[i], 0.0005), reason: 'frame $i');
    }
    expect(await times(copy, 'a:0'), await times(source, 'a:0'));
  });

  test('sound MP4 cannot hold becomes AAC, from a QuickTime file', () async {
    final source = await make('gopro.mov', [
      ...picture,
      ...tone,
      ...h264,
      ...['-c:a', 'pcm_s16le', '-ac', '2'],
    ]);
    final copy = await streams(await encode(source));
    expect(copy.map((s) => s['codec_name']), ['h264', 'aac']);
    expect(copy.last['channels'], 2);
  });

  test('an old camera clip, untagged and with slow MP3 sound', () async {
    final source = await make('old.avi', [
      ...picture,
      ...tone,
      ...h264,
      ...['-c:a', 'libmp3lame', '-ar', '11025'],
    ]);
    final copy = await streams(await encode(source));
    expect(copy.map((s) => s['codec_name']), ['h264', 'aac']);
    expect(copy.first['color_space'], 'smpte170m');
  });

  test('a clip with no sound, and one in Matroska, are encoded', () async {
    final source = await make('silent.mkv', [
      ...picture,
      ...['-c:v', 'libx265', '-x265-params', 'log-level=error'],
      ...['-pix_fmt', 'yuv420p'],
    ]);
    final copy = await streams(await encode(source));
    expect(copy.map((s) => s['codec_name']), ['hevc']);
  });

  test('a cover picture is not taken for the video', () async {
    final cover = await make('cover.png', [
      ...['-f', 'lavfi', '-i', 'color=red:s=64x64', '-frames:v', '1'],
      // One file, whatever the "%" in the folder's name.
      ...['-update', '1'],
    ]);
    final source = await make('cover.mp4', [
      ...['-i', cover.path],
      ...picture,
      ...['-map', '0', '-map', '1'],
      ...['-c:v:0', 'copy', '-disposition:v:0', 'attached_pic'],
      ...['-c:v:1', 'libx264', '-pix_fmt:v:1', 'yuv420p'],
    ]);
    final copy = await streams(await encode(source));
    expect(copy.map((s) => (s['codec_name'], s['width'])), [('h264', 320)]);
  });

  test('a clip with the old PAL curve keeps its tags', () async {
    final source = await make('pal.mp4', [
      ...picture,
      ...['-vf', 'setparams=color_trc=bt470bg:color_primaries=bt470bg'],
      ...h264,
      ...['-color_trc', 'gamma28', '-color_primaries', 'bt470bg'],
    ]);
    expect((await streams(source)).first['color_transfer'], 'bt470bg');
    final copy = (await streams(await encode(source))).first;
    expect(copy['color_transfer'], 'bt470bg');
    expect(copy['color_primaries'], 'bt470bg');
  });

  test('a Matroska clip cut from a longer one starts at zero', () async {
    final source = await make('cut.mkv', [
      ...picture,
      ...tone,
      ...h264,
      ...['-c:a', 'aac', '-output_ts_offset', '5'],
    ]);
    final want = await times(source, 'v:0');
    expect(want.first, greaterThan(4.9));
    final got = await times(await encode(source), 'v:0');
    expect(got, hasLength(want.length));
    expect(got.first, lessThan(0.1));
    expect(got.last - got.first, closeTo(want.last - want.first, 0.002));
  });

  // Between two filters that share no pixel format ffmpeg puts a conversion
  // of its own and says nothing: 4.4 so clipped the tables to 1, and with
  // them every correction that brightens.
  for (final tenBit in [false, true]) {
    test('ffmpeg converts nothing unasked, ten bit: $tenBit', () async {
      final source = await make('plain.mp4', [
        ...picture,
        ...(tenBit
            ? [
                ...['-c:v', 'libx265', '-pix_fmt', 'yuv420p10le'],
                ...['-x265-params', 'log-level=error:transfer=smpte2084'],
              ]
            : h264),
      ]);
      final copy = File(p.join(dir.path, 'copy.mp4'));
      await LinuxFfmpegColorEncoder(
        start: (executable, arguments, {workingDirectory}) => Process.start(
          executable,
          ['-noauto_conversion_filters', ...arguments],
          workingDirectory: workingDirectory,
        ),
      ).encodeWithColor(source: source, output: copy, timeline: testTimeline);
      final video = (await streams(copy)).first;
      expect(video['pix_fmt'], tenBit ? 'yuv420p10le' : 'yuv420p');
      if (tenBit) expect(video['color_transfer'], 'smpte2084');
    });
  }

  test('the last correction is the one held to the end', () async {
    final source = await make('grey.mp4', [
      ...['-f', 'lavfi', '-i', 'color=c=0x808080:s=320x240:d=2:r=30'],
      ...h264,
    ]);
    List<double> gain(double g) => [
      for (var row = 0; row < 4; row++)
        for (var column = 0; column < 5; column++)
          row != column
              ? 0
              : row == 3
              ? 1
              : g,
    ];
    final copy = File(p.join(dir.path, 'copy.mp4'));
    // Two tables: one for 20 ms, halfway, and the last.
    await LinuxFfmpegColorEncoder().encodeWithColor(
      source: source,
      output: copy,
      timeline: ColorTimeline([
        ColorTimelineKey(timeMs: 0, matrix: gain(1)),
        ColorTimelineKey(timeMs: 40, matrix: gain(2)),
      ]),
    );
    for (final at in [0.5, 1.8]) {
      final seen = await lumaAt(
        ffmpeg,
        ffprobe,
        copy,
        at,
        160,
        120,
        tenBit: false,
      );
      expect(seen.luma, closeTo(235, 3), reason: 'at $at s');
    }
  });

  test('a turned Matroska clip stays turned', () async {
    final plain = await make('plain.mp4', [...picture, ...h264]);
    for (final degrees in [90, -90, 180]) {
      final turn = await turnArguments(ffmpeg, degrees);
      final source = await make('turned$degrees.mkv', [
        ...turn.input,
        ...['-i', plain.path, '-c', 'copy'],
        ...turn.output,
      ]);
      Future<int> rotation(File file) async => parseLinuxSourceInfo(
        jsonEncode({'streams': await streams(file)}),
      )!.rotation;
      if (await rotation(source) == 0) {
        markTestSkipped('this ffmpeg writes no rotation to Matroska');
        return;
      }
      expect(await rotation(await encode(source)), degrees);
    }
  });

  test('an overlay sits right on a clip with oblong pixels', () async {
    // Shown 1920 wide, stored 1440: a camcorder's 16:9.
    final source = await make('oblong.mp4', [
      ...['-f', 'lavfi', '-i', 'color=c=0x808080:s=1440x1080:d=1:r=10'],
      ...['-vf', 'setsar=4/3'],
      ...h264,
    ]);
    final shown = (await readMp4DisplaySize(source))!;
    expect((shown.width, shown.height), (1920, 1080));
    final sprite = File(p.join(dir.path, whiteSprite));
    await solidPng(ffmpeg, sprite, 'white');
    final copy = await encode(
      source,
      overlay: OverlayTimeline(
        sprites: [
          OverlaySprite(
            id: 1,
            path: sprite.path,
            width: spriteSize,
            height: spriteSize,
          ),
        ],
        placements: [
          OverlayPlacement(
            spriteId: 1,
            startMs: 0,
            endMs: 1000,
            keys: const [OverlayKeyframe(0, OverlayRect(1600, 0, 320, 200))],
          ),
        ],
      ),
    );
    Future<int> luma(int x) async =>
        (await lumaAt(ffmpeg, ffprobe, copy, 0.5, x, 100, tenBit: false)).luma;
    // In stored pixels it runs from 1200 to 1440.
    expect(await luma(1220), closeTo(235, 4));
    expect(await luma(1420), closeTo(235, 4));
    expect(await luma(1180), inInclusiveRange(100, 200));
  });

  test('the copy is about the size of its source', () async {
    final source = await make('noisy.mp4', [
      ...['-f', 'lavfi', '-i', 'testsrc2=s=1280x720:d=4:r=30'],
      ...['-vf', 'noise=alls=60:allf=t'],
      ...h264,
      ...['-preset', 'ultrafast', '-b:v', '20M', '-maxrate', '20M'],
      ...['-bufsize', '10M'],
    ]);
    final copy = await encode(source);
    expect(
      await copy.length() / await source.length(),
      inInclusiveRange(0.6, 1.4),
    );
  });

  test('a cancel while the overlay is fed in ends at once', () async {
    final source = await make('long.mp4', [
      ...['-f', 'lavfi', '-i', 'testsrc2=s=1280x720:d=60:r=30'],
      ...h264,
      ...['-preset', 'ultrafast'],
    ]);
    final sprite = File(p.join(dir.path, whiteSprite));
    await solidPng(ffmpeg, sprite, 'white');
    final cancel = ColorEncodeCancel();
    final copy = File(p.join(dir.path, 'copy.mp4'));
    final sinceCancel = Stopwatch();
    await expectLater(
      LinuxFfmpegColorEncoder().encodeWithColor(
        source: source,
        output: copy,
        timeline: testTimeline,
        cancel: cancel,
        onProgress: (fraction) {
          if (fraction == 0 || cancel.isCancelled) return;
          sinceCancel.start();
          cancel.cancel();
        },
        overlay: OverlayTimeline(
          sprites: [
            OverlaySprite(
              id: 1,
              path: sprite.path,
              width: spriteSize,
              height: spriteSize,
            ),
          ],
          placements: [
            // Moving, so a picture is drawn for every step.
            OverlayPlacement(
              spriteId: 1,
              startMs: 0,
              endMs: 60000,
              keys: const [
                OverlayKeyframe(0, OverlayRect(0, 0, 64, 64)),
                OverlayKeyframe(60000, OverlayRect(1200, 600, 64, 64)),
              ],
            ),
          ],
        ),
      ),
      throwsA(isA<TranscodeCancelledException>()),
    );
    expect(sinceCancel.elapsed, lessThan(const Duration(seconds: 5)));
    expect(copy.existsSync(), isFalse);
    expect(File('${copy.path}.tmp').existsSync(), isFalse);
  });

  for (final (degrees, x, y) in [
    // Where the displayed top left corner is in the stored 320x240 frame.
    (0, 16, 16),
    (90, 320 - 16, 16),
    (180, 320 - 16, 240 - 16),
    (-90, 16, 240 - 16),
  ]) {
    test('an overlay is upright on a clip turned $degrees', () async {
      final plain = await make('plain.mp4', [
        ...['-f', 'lavfi', '-i', 'color=c=0x808080:s=320x240:d=1:r=30'],
        ...h264,
      ]);
      final turn = await turnArguments(ffmpeg, degrees);
      final source = degrees == 0
          ? plain
          : await make('turned.mp4', [
              ...turn.input,
              ...['-i', plain.path, '-c', 'copy'],
              ...turn.output,
            ]);
      final sprite = File(p.join(dir.path, whiteSprite));
      await solidPng(ffmpeg, sprite, 'white', rightHalf: 'black');
      final copy = await encode(
        source,
        overlay: OverlayTimeline(
          sprites: [
            OverlaySprite(
              id: 1,
              path: sprite.path,
              width: spriteSize,
              height: spriteSize,
            ),
          ],
          placements: [
            OverlayPlacement(
              spriteId: 1,
              startMs: 0,
              endMs: 1000,
              keys: const [OverlayKeyframe(0, OverlayRect(0, 0, 64, 64))],
            ),
          ],
        ),
      );
      Future<int> luma(int x, int y) async =>
          (await lumaAt(ffmpeg, ffprobe, copy, 0.5, x, y, tenBit: false)).luma;
      expect(await luma(12, 32), closeTo(235, 4), reason: 'white on the left');
      expect(await luma(52, 32), lessThan(60), reason: 'black on the right');
      expect(await luma(100, 32), inInclusiveRange(100, 200), reason: 'clip');
      // And in the stored frame it sits at the corner the turn leads to.
      final stored = await Process.run(ffmpeg, [
        ...['-v', 'error', '-noautorotate', '-i', copy.path],
        ...['-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-'],
      ], stdoutEncoding: null);
      final corner =
          (stored.stdout as List<int>)[(y == 240 ? 239 : y) * 320 + x];
      expect(corner, anyOf(greaterThan(225), lessThan(60)), reason: '$x,$y');
    });
  }
}
