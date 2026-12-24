import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation.dart';
import 'package:submersion/core/services/headless_file_logging.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/demo_mode/data/demo_paths.dart';
import 'package:submersion/features/voice_actions/data/background_voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_question.dart';

/// Where the answer is sent. Swift and Kotlin listen on the same name.
const voiceActionsChannel = MethodChannel('app.submersion/voice_actions');

/// Sent in place of a question while the phone itself is locked.
const deviceLockedArgument = 'device_locked';

/// The Dart `main` that Swift and Kotlin start, in an engine with no screen,
/// for one question a voice assistant asked.
///
/// [args] holds a [VoiceQuestion.wireName] or [deviceLockedArgument]. Always
/// sends one `answer`, after which the native side destroys the engine.
@pragma('vm:entry-point')
Future<void> voiceActionMain(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final answer = await answerVoiceArgument(args.firstOrNull);
  // The engine goes as soon as the answer arrives, and queued log lines with
  // it.
  await LoggerService.flushPendingWrites();
  await voiceActionsChannel.invokeMethod<void>('answer', {
    'kind': answer.kind.name,
    'text': answer.text,
  });
}

/// What [voiceActionMain] sends for its [argument].
///
/// [isolate] is a test seam: the real one replaces the plugins of the whole
/// process.
@visibleForTesting
Future<VoiceAnswer> answerVoiceArgument(
  String? argument, {
  Future<void> Function() isolate = installDataIsolation,
}) async {
  if (argument == deviceLockedArgument) {
    return voiceRefusal(VoiceAnswerKind.locked);
  }
  const log = LoggerService('VoiceActions');
  final question = VoiceQuestion.fromWireName(argument);
  if (question == null) {
    log.error('Unknown voice question: $argument');
    return voiceRefusal(VoiceAnswerKind.unreadable);
  }
  try {
    // Before any storage (order pinned by data_isolation_entry_points_test).
    await isolate();
    final prefs = await SharedPreferences.getInstance();
    await attachHeadlessFileLogging(prefs);
    return await answerInBackground(
      question,
      prefs: prefs,
      demoPaths: await DemoPaths.resolve(),
    );
  } catch (e, stackTrace) {
    log.error(
      'Voice question $argument could not start',
      error: e,
      stackTrace: stackTrace,
    );
    return voiceRefusal(VoiceAnswerKind.unreadable);
  }
}
