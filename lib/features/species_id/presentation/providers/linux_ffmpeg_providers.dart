import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_presence.dart';

/// Looks for `ffmpeg` on PATH and records it in [linuxFfmpegFound]; a
/// provider so tests swap in a fake (issue #5195). Under the test harness
/// [lookForLinuxFfmpeg] runs a stand-in, so no test starts ffmpeg.
final ffmpegProbeProvider = Provider<Future<bool> Function()>(
  (ref) => lookForLinuxFfmpeg,
);

/// Whether video scanning on Linux has the `ffmpeg` it needs, looked for
/// again each time a page watching this opens (it is disposed when the page
/// goes), so installing ffmpeg takes effect without a restart. Pages watch
/// it to rebuild once the look is done: [visionVideoRuns] then reads the
/// fresh [linuxFfmpegFound]. Off Linux it never looks and is false.
final linuxFfmpegCheckProvider = FutureProvider.autoDispose<bool>((ref) async {
  if (!ref.watch(isLinuxPlatformProvider)) return false;
  await ref.watch(ffmpegProbeProvider)();
  return linuxFfmpegFound;
});
