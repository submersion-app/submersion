import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import '../../integration_test/helpers/color_encode_in_app.dart';
import 'harness.dart';

/// Phase 2 of `scripts/testing/run_color_encode_it.sh linux` (issue #3606):
/// the Linux colour encoder on the system's ffmpeg. It is plain Dart, so
/// unlike the other platforms' it needs no built app, and a Mac with ffmpeg
/// runs it too.
void main() {
  // On the real clock: a real process never ends on the fake one.
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  colorEncodeInAppTests(
    engine: 'ffmpeg',
    onThisPlatform: Platform.isLinux || Platform.isMacOS,
    root: () async => colorItDirs().first,
    encoder: LinuxFfmpegColorEncoder.new,
    // It asks ffprobe and ffmpeg a few things first, slowly on a busy host.
    cancelBy: const Duration(seconds: 20),
  );
}
