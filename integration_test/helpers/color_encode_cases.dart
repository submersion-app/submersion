import 'package:path/path.dart' as p;
import 'package:submersion_transcoder/submersion_transcoder.dart';

/// The colour-encode integration cases (issue #3521), shared by the in-app
/// encode test and the host-side tools that make its inputs and check its
/// outputs (tool/color_encode_it, scripts/testing/run_color_encode_it.sh).

/// The folder, in the app's temp directory, holding `in/` and `out/`.
const colorItFolder = 'color_it';

/// A long clip for the cancel test.
const longCase = ColorCase('long', codec: 'h264', transfer: SignalTransfer.sdr);

/// A clip to synthesize, and what the encode must keep.
class ColorCase {
  const ColorCase(
    this.name, {
    required this.codec,
    required this.transfer,
    this.rotation = 0,
    this.startOffsetSeconds = 0,
    this.tenBitSdr = false,
  });

  final String name;

  /// The clip's file name, the same for input and output.
  String get fileName => '${name.replaceAll(' ', '_')}.mp4';

  /// ffprobe codec_name of source and copy: 'h264' or 'hevc'.
  final String codec;
  final SignalTransfer transfer;
  final int rotation;
  final double startOffsetSeconds;

  /// A 10-bit clip without HDR (GoPro and some Android phones).
  final bool tenBitSdr;

  bool get tenBit => tenBitSdr || transfer != SignalTransfer.sdr;
}

const colorCases = [
  ColorCase('h264 sdr', codec: 'h264', transfer: SignalTransfer.sdr),
  ColorCase('hevc sdr', codec: 'hevc', transfer: SignalTransfer.sdr),
  ColorCase(
    'hevc sdr 10-bit',
    codec: 'hevc',
    transfer: SignalTransfer.sdr,
    tenBitSdr: true,
  ),
  ColorCase('hevc hlg 10-bit', codec: 'hevc', transfer: SignalTransfer.hlg),
  ColorCase('hevc pq 10-bit', codec: 'hevc', transfer: SignalTransfer.pq),
  ColorCase(
    'rotated 90 h264',
    codec: 'h264',
    transfer: SignalTransfer.sdr,
    rotation: 90,
  ),
  ColorCase(
    'h264 with a start offset',
    codec: 'h264',
    transfer: SignalTransfer.sdr,
    startOffsetSeconds: 1.5,
  ),
];

/// Identity at the start, warm with a brightness offset at 2 s.
final testTimeline = ColorTimeline([
  ColorTimelineKey(
    timeMs: 0,
    matrix: const [
      1, 0, 0, 0, 0, //
      0, 1, 0, 0, 0, //
      0, 0, 1, 0, 0, //
      0, 0, 0, 1, 0, //
    ],
  ),
  ColorTimelineKey(
    timeMs: 2000,
    matrix: const [
      1.3, 0, 0, 0, 10, //
      0, 1, 0, 0, 10, //
      0, 0, 0.7, 0, 10, //
      0, 0, 0, 1, 0, //
    ],
  ),
]);

/// An overlay export case (issue #5143): a clip encoded with [overlayTimeline]
/// (when [overlay]) and brought down to [shortSide] (when set).
class OverlayCase {
  const OverlayCase(
    this.clip, {
    this.overlay = true,
    this.shortSide,
    this.width = 640,
    this.height = 360,
  });

  final ColorCase clip;
  final bool overlay;
  final int? shortSide;

  /// The synthesized clip's stored size.
  final int width;
  final int height;

  String get name => clip.name;
  String get fileName => clip.fileName;
}

const overlayCases = [
  OverlayCase(
    ColorCase('h264 sdr overlay', codec: 'h264', transfer: SignalTransfer.sdr),
  ),
  OverlayCase(
    ColorCase('hevc pq overlay', codec: 'hevc', transfer: SignalTransfer.pq),
  ),
  OverlayCase(
    ColorCase('hevc hlg overlay', codec: 'hevc', transfer: SignalTransfer.hlg),
  ),
  OverlayCase(
    ColorCase(
      'rotated 90 h264 overlay',
      codec: 'h264',
      transfer: SignalTransfer.sdr,
      rotation: 90,
    ),
  ),
  OverlayCase(
    ColorCase(
      'hevc pq 1080 to 720 overlay',
      codec: 'hevc',
      transfer: SignalTransfer.pq,
    ),
    shortSide: 720,
    width: 1920,
    height: 1080,
  ),
  OverlayCase(
    ColorCase('h264 sdr 720p', codec: 'h264', transfer: SignalTransfer.sdr),
    overlay: false,
    shortSide: 720,
    width: 1920,
    height: 1080,
  ),
];

/// The sprites the overlay cases draw, written beside the input clips. The
/// white one's right half is black, so a sprite drawn turned or mirrored in
/// its rect shows as black where white belongs.
const whiteSprite = 'sprite_white.png';
const redSprite = 'sprite_red.png';
const spriteSize = 64;

/// Where the white sprite sits for the whole clip, in display pixels.
const whiteRect = OverlayRect(32, 32, 64, 64);

/// The red sprite moves from x 100 at 0 ms to x 200 at 2000 ms: at 1 s its
/// left edge is at 150.
const redFrom = OverlayRect(100, 32, 64, 64);
const redTo = OverlayRect(200, 32, 64, 64);

OverlayTimeline overlayTimeline(String spriteDir) => OverlayTimeline(
  sprites: [
    OverlaySprite(
      id: 1,
      path: p.join(spriteDir, whiteSprite),
      width: spriteSize,
      height: spriteSize,
    ),
    OverlaySprite(
      id: 2,
      path: p.join(spriteDir, redSprite),
      width: spriteSize,
      height: spriteSize,
    ),
  ],
  placements: [
    OverlayPlacement(
      spriteId: 1,
      startMs: 0,
      endMs: 60000,
      keys: const [OverlayKeyframe(0, whiteRect)],
    ),
    OverlayPlacement(
      spriteId: 2,
      startMs: 0,
      endMs: 60000,
      keys: const [OverlayKeyframe(0, redFrom), OverlayKeyframe(2000, redTo)],
    ),
  ],
);

/// No correction: the overlay's colours are checked as drawn.
final identityTimeline = ColorTimeline([
  ColorTimelineKey(
    timeMs: 0,
    matrix: const [
      1, 0, 0, 0, 0, //
      0, 1, 0, 0, 0, //
      0, 0, 1, 0, 0, //
      0, 0, 0, 1, 0, //
    ],
  ),
]);
