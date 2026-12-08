import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

class _Engine implements TranscodeEngine {
  _Engine([this.hold]);

  /// Awaited before each extraction answers, to keep it running.
  final Future<void>? hold;
  int calls = 0;

  @override
  Future<List<Uint8List?>> extractFrames({
    required File source,
    required List<Duration> times,
    int maxDimension = 160,
    bool exact = false,
  }) async {
    calls++;
    await hold;
    return [for (final _ in times) Uint8List(1)];
  }

  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<VideoProbe?> probe(File source) async => null;
  @override
  Future<void> transcode({
    required File source,
    required File output,
    required TranscodeTarget target,
    VideoProbe? probe,
    void Function(double fraction)? onProgress,
  }) async {}
}

Future<List<Uint8List?>> _extract([_Engine? engine]) => extractFramesGated(
  engine ?? _Engine(),
  path: '/v/dive.mp4',
  times: const [Duration.zero],
  timeout: const Duration(seconds: 5),
);

/// The app's one-at-a-time frame gate is process-wide. CI and the pre-push
/// hook run many test files in one isolate, so a widget test, whose fake
/// async zone stops running microtasks when it ends, can be the first to
/// extract a frame. A gate chained in that zone held every later
/// extraction in the isolate, and video_color_track_provider_test timed out
/// in the hook's bundle while passing alone.
void main() {
  testWidgets('a widget test extracts a frame first', (tester) async {
    expect(await _extract(), hasLength(1));
  });

  test('a later extraction outside it still gets its turn', () async {
    expect(await _extract().timeout(const Duration(seconds: 10)), hasLength(1));
  });

  test('turns from two zones that overlap still run one at a time', () async {
    final release = Completer<void>();
    final slow = _Engine(release.future);
    final next = _Engine();

    final first = runZoned(() => _extract(slow));
    final second = _extract(next);
    await pumpEventQueue();
    expect(slow.calls, 1);
    expect(next.calls, 0, reason: 'the second waits for the first');

    release.complete();
    await first;
    await second;
    expect(next.calls, 1);
  });
}
