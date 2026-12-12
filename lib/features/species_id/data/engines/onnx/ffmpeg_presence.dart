import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';

/// Looks for `ffmpeg` and `ffprobe` on PATH and records the answer in
/// [linuxFfmpegFound], which turns video scanning on Linux on or off
/// (issue #5195). Returns whether the answer changed, so a page that asked
/// can rebuild. Both must run: the frame reader probes with one and decodes
/// with the other.
Future<bool> refreshLinuxFfmpeg({
  FfmpegLauncher launcher = const SystemFfmpegLauncher(),
}) async {
  final found =
      await _runs(launcher, 'ffmpeg') && await _runs(launcher, 'ffprobe');
  final changed = found != linuxFfmpegFound;
  linuxFfmpegFound = found;
  return changed;
}

Future<bool> _runs(FfmpegLauncher launcher, String executable) async {
  try {
    return (await launcher.run(executable, const ['-version'])).exitCode == 0;
  } on FfmpegMissingException {
    return false;
  }
}
