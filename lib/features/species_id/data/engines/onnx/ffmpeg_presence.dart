import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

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
/// (issue #5195), whether it lacks the decoders camera videos need in
/// [linuxFfmpegLimited], and whether it can write videos in
/// [linuxFfmpegEncodes]. Returns whether any answer changed, so a page
/// that asked can rebuild. Both must run: the frame reader probes with one
/// and decodes with the other. A run that does not answer within [timeout]
/// counts as not found: startup waits on this look.
Future<bool> refreshLinuxFfmpeg({
  FfmpegLauncher launcher = const SystemFfmpegLauncher(),
  Duration timeout = const Duration(seconds: 5),
}) async {
  // ffprobe is looked for only once ffmpeg answers, so a missing or hung
  // ffmpeg costs one run at most. Listing the decoders also shows that
  // ffmpeg runs.
  final decoders = await _output(launcher, 'ffmpeg', const [
    '-hide_banner',
    '-decoders',
  ], timeout);
  final found =
      decoders != null &&
      await _output(launcher, 'ffprobe', const ['-version'], timeout) != null;
  final limited =
      found && !_cameraDecoders.every((name) => ffmpegLists(decoders, name));
  final encoders = found
      ? await _output(launcher, 'ffmpeg', const [
          '-hide_banner',
          '-encoders',
        ], timeout)
      : null;
  final encodes = encoders != null && ffmpegLists(encoders, 'libx264');
  final changed =
      found != linuxFfmpegFound ||
      limited != linuxFfmpegLimited ||
      encodes != linuxFfmpegEncodes;
  linuxFfmpegFound = found;
  linuxFfmpegLimited = limited;
  linuxFfmpegEncodes = encodes;
  return changed;
}

/// The decoders for what most cameras and phones record.
const _cameraDecoders = ['h264', 'hevc'];

/// What [executable] printed, or null when it is missing, fails or does not
/// answer within [timeout].
Future<String?> _output(
  FfmpegLauncher launcher,
  String executable,
  List<String> arguments,
  Duration timeout,
) async {
  try {
    // The launcher stops a hung run at [timeout]; the outer limit holds even
    // for one that does not.
    final result = await launcher
        .run(executable, arguments, timeout: timeout)
        .timeout(timeout + const Duration(seconds: 1));
    return result.exitCode == 0 ? result.stdout : null;
  } on FfmpegMissingException {
    return null;
  } on TimeoutException {
    return null;
  }
}
