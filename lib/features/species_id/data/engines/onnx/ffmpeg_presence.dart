import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_process.dart';

/// Stands in for [refreshLinuxFfmpeg] in [lookForLinuxFfmpeg], for tests:
/// `applyGlobalTestDefaults` sets it, so a test run on a Linux host never
/// starts ffmpeg or changes [linuxFfmpegFound] for the files after it.
@visibleForTesting
Future<bool> Function()? debugLinuxFfmpegProbeOverride;

/// [refreshLinuxFfmpeg] with its defaults, or the test harness's stand-in:
/// what `ffmpegProbeProvider` runs.
Future<bool> lookForLinuxFfmpeg() =>
    (debugLinuxFfmpegProbeOverride ?? refreshLinuxFfmpeg)();

/// Looks for `ffmpeg` and `ffprobe` on PATH and records the answer in
/// [linuxFfmpegFound], which turns video scanning on Linux on or off
/// (issue #5195). Returns whether the answer changed, so a page that asked
/// can rebuild. Both must run: the frame reader probes with one and decodes
/// with the other. A run that does not answer within [timeout] counts as
/// not found: startup waits on this look.
Future<bool> refreshLinuxFfmpeg({
  FfmpegLauncher launcher = const SystemFfmpegLauncher(),
  Duration timeout = const Duration(seconds: 5),
}) async {
  // ffprobe is looked for only once ffmpeg answers, so a missing or hung
  // ffmpeg costs one run at most.
  final found =
      await _runs(launcher, 'ffmpeg', timeout) &&
      await _runs(launcher, 'ffprobe', timeout);
  final changed = found != linuxFfmpegFound;
  linuxFfmpegFound = found;
  return changed;
}

Future<bool> _runs(
  FfmpegLauncher launcher,
  String executable,
  Duration timeout,
) async {
  try {
    // The launcher stops a hung run at [timeout]; the outer limit holds even
    // for one that does not.
    final result = await launcher
        .run(executable, const ['-version'], timeout: timeout)
        .timeout(timeout + const Duration(seconds: 1));
    return result.exitCode == 0;
  } on FfmpegMissingException {
    return false;
  } on TimeoutException {
    return false;
  }
}
