import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/background_service.dart';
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

/// Answers [question] with no screen: checks that the logbook may be read,
/// opens it, reads and closes it.
///
/// Never throws and never creates, upgrades or repairs a database. Whatever
/// stops it is said in the phone's language, because the diver's own setting
/// is inside the logbook.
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
  Future<VoiceAnswer> openAndAnswer() async {
    final refusal = await _open(
      prefs,
      demoPaths,
      isIOS: isIOS ?? HostPlatform.isIOS,
    );
    if (refusal != null) {
      _log.info('Voice question ${question.wireName}: ${refusal.name}');
      return voiceRefusal(refusal);
    }
    return (answer ?? VoiceAnswerer().answer)(question);
  }

  try {
    // One limit for both: the assistant waits for the sum.
    return await openAndAnswer().timeout(timeout);
  } catch (e, stackTrace) {
    _log.error(
      'Voice question ${question.wireName} failed',
      error: e,
      stackTrace: stackTrace,
    );
    return voiceRefusal(VoiceAnswerKind.unreadable);
  } finally {
    await _close();
  }
}

/// A [kind] that is not an answer, in the phone's language.
VoiceAnswer voiceRefusal(VoiceAnswerKind kind) =>
    VoiceAnswer(kind, voiceRefusalSentence(l10nForLocaleTag('system'), kind));

/// Opens the diver's database, or says why it stays closed.
Future<VoiceAnswerKind?> _open(
  SharedPreferences prefs,
  DemoPaths demoPaths, {
  required bool isIOS,
}) async {
  // First: with App Lock on nothing is even looked for.
  if (SecurityPreferences(prefs).appLockEnabled) return VoiceAnswerKind.locked;
  if (backgroundWorkBlockedByDemoMode(demoPaths)) {
    return VoiceAnswerKind.demoMode;
  }

  if (!await prepareHeadlessDatabaseLocation(prefs: prefs)) {
    final config = await DatabaseLocationService(prefs).getStorageConfig();
    return isIOS && config.isCustomLocation
        ? VoiceAnswerKind.folderUnreachable
        : VoiceAnswerKind.unreadable;
  }

  final database = DatabaseService.instance;
  final path = await database.databasePath;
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
    if (version == null || version == 0) return VoiceAnswerKind.unreadable;
  } on DatabaseLockedException {
    return VoiceAnswerKind.locked;
  }

  return await openHeadlessDatabase(log: _log)
      ? null
      : VoiceAnswerKind.upgradePending;
}

Future<void> _close() async {
  try {
    await DatabaseService.instance.close().timeout(_closeTimeout);
  } catch (e) {
    _log.warning('Voice question: the database did not close: $e');
  }
}
