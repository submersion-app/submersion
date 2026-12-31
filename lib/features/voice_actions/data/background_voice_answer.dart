import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/background_service.dart';
import 'package:submersion/core/services/database_file_turn.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/security/database_locked_exception.dart';
import 'package:submersion/core/services/security/security_preferences.dart';
import 'package:submersion/features/demo_mode/data/demo_paths.dart';
import 'package:submersion/features/voice_actions/data/voice_answerer.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_question.dart';
import 'package:submersion/features/voice_actions/domain/voice_sentences.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('VoiceActions');

/// How long closing may hold back an answer that is already known.
const _closeTimeout = Duration(seconds: 1);

/// How long to wait for a restore that is swapping the file.
const _swapTimeout = Duration(seconds: 2);

/// Answers [question] with no screen: checks that the logbook may be read,
/// opens it, reads and closes it.
///
/// Never throws and never creates, upgrades or repairs a database. Whatever
/// stops it is said in the phone's language, because the diver's own setting
/// is inside the logbook.
///
/// A logbook still being opened after [timeout] is not read, and is closed
/// when it is open.
///
/// [answer] and [isIOS] are test seams.
Future<VoiceAnswer> answerInBackground(
  VoiceQuestion question, {
  required SharedPreferences prefs,
  required DemoPaths demoPaths,
  Future<VoiceAnswer> Function(VoiceQuestion)? answer,
  Duration timeout = const Duration(seconds: 10),
  bool? isIOS,
}) async {
  final running = Stopwatch()..start();
  final answered = Completer<VoiceAnswer>();
  void settle(VoiceAnswer answer) {
    if (!answered.isCompleted) answered.complete(answer);
  }

  void refuse(VoiceAnswerKind kind) {
    _log.info('Voice question ${question.wireName}: ${kind.name}');
    settle(voiceRefusal(kind));
  }

  Duration timeLeft() {
    final left = timeout - running.elapsed;
    if (left > Duration.zero) return left;
    throw TimeoutException('No time left to read the logbook', timeout);
  }

  Future<void> openAndAnswer() async {
    try {
      final refusal = await _refuseUnlocated(
        prefs,
        demoPaths,
        isIOS: isIOS ?? HostPlatform.isIOS,
      );
      if (refusal != null) return refuse(refusal);

      // Until the database is closed: a restore may not swap the file before.
      final path = await DatabaseService.instance.databasePath;
      await inDatabaseFileTurn(path, () async {
        final refusal = await _refuseUnreadable(path, prefs);
        if (refusal != null) return refuse(refusal);
        timeLeft();
        try {
          if (!await openHeadlessDatabase(log: _log)) {
            return refuse(VoiceAnswerKind.upgradePending);
          }
          settle(
            await (answer ?? VoiceAnswerer().answer)(
              question,
            ).timeout(timeLeft()),
          );
        } finally {
          await DatabaseService.instance.close();
        }
      }, limit: _swapTimeout);
    } catch (e, stackTrace) {
      _log.error(
        'Voice question ${question.wireName} failed',
        error: e,
        stackTrace: stackTrace,
      );
      settle(voiceRefusal(VoiceAnswerKind.unreadable));
    }
  }

  final work = openAndAnswer();
  final result = await answered.future.timeout(
    timeout,
    onTimeout: () {
      _log.error('Voice question ${question.wireName}: no answer in time');
      return voiceRefusal(VoiceAnswerKind.unreadable);
    },
  );
  await work.timeout(
    _closeTimeout,
    onTimeout: () =>
        _log.warning('Voice question: the database is not closed yet'),
  );
  return result;
}

/// A [kind] that is not an answer, in the phone's language.
VoiceAnswer voiceRefusal(VoiceAnswerKind kind) =>
    VoiceAnswer(kind, voiceRefusalSentence(l10nForLocaleTag('system'), kind));

/// Why the logbook may not be looked for or was not found, or null.
Future<VoiceAnswerKind?> _refuseUnlocated(
  SharedPreferences prefs,
  DemoPaths demoPaths, {
  required bool isIOS,
}) async {
  // First: with App Lock on nothing is even looked for.
  if (SecurityPreferences(prefs).appLockEnabled) return VoiceAnswerKind.locked;
  if (backgroundWorkBlockedByDemoMode(demoPaths)) {
    return VoiceAnswerKind.demoMode;
  }
  if (await prepareHeadlessDatabaseLocation(prefs: prefs)) return null;
  final config = await DatabaseLocationService(prefs).getStorageConfig();
  return isIOS && config.isCustomLocation
      ? VoiceAnswerKind.folderUnreachable
      : VoiceAnswerKind.unreadable;
}

/// Why the logbook at [path] may not be opened, or null.
Future<VoiceAnswerKind?> _refuseUnreadable(
  String path,
  SharedPreferences prefs,
) async {
  final database = DatabaseService.instance;
  final journal = database.restoreJournalFor(path);
  // The live file may be the backup being restored. Only the app settles it.
  if (journal.hasMarker || journal.pendingAsidePath != null) {
    return VoiceAnswerKind.unreadable;
  }

  if (!await prepareHeadlessDatabaseKey(prefs: prefs)) {
    return VoiceAnswerKind.locked;
  }

  try {
    // An empty file has version 0, and opening it would create a logbook.
    final version = DatabaseService.getStoredSchemaVersion(
      path,
      keyHex: database.databaseKeyHex,
    );
    return version == null || version == 0 ? VoiceAnswerKind.unreadable : null;
  } on DatabaseLockedException {
    return VoiceAnswerKind.locked;
  }
}
