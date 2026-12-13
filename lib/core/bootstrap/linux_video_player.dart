import 'package:flutter/foundation.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';

import 'package:submersion/core/platform/host_platform.dart';

/// Makes media_kit (libmpv) `video_player`'s backend on Linux, which has no
/// player of its own (issue #5195). Every other platform keeps the backend
/// it already has. Called by the main window before the first
/// `VideoPlayerController` is made. The profile pop-out window (#5078)
/// shows no video and its runner registers no media plugin, so it does not
/// call this.
///
/// libmpv is linked into the Linux app, so a machine without it never
/// reaches this call; nothing here guards against a missing library.
///
/// [linux] and [register] are for tests.
void registerLinuxVideoPlayer({bool? linux, void Function()? register}) {
  if (!(linux ?? (!kIsWeb && HostPlatform.isLinux))) return;
  (register ?? _registerMediaKit)();
}

// The real registration loads libmpv, which no test host has.
// coverage:ignore-start
void _registerMediaKit() => VideoPlayerMediaKit.ensureInitialized(linux: true);
// coverage:ignore-end
