import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_file_turn.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/security/database_security_key_store.dart';
import 'package:submersion/core/services/security/database_security_service.dart';
import 'package:submersion/core/services/security/database_security_sidecar.dart';
import 'package:submersion/core/services/sync/crypto/keyslots.dart';
import 'package:submersion/features/demo_mode/data/demo_paths.dart';
import 'package:submersion/features/voice_actions/data/background_voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_question.dart';

import '../../../helpers/fake_path_provider.dart';
import '../../../support/fake_keychain_storage.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.docsPath, {this.after});
  final String docsPath;
  final Future<void>? after;

  @override
  Future<String?> getApplicationDocumentsPath() async {
    await after;
    return docsPath;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const fine = VoiceAnswer(VoiceAnswerKind.answered, 'fine');
  late Directory tempDir;
  late String dbPath;
  late DemoPaths demoPaths;
  var forbiddenReads = 0;

  setUp(() {
    forbiddenReads = 0;
    tempDir = Directory.systemTemp.createTempSync('voice-answer-');
    dbPath = p.join(tempDir.path, 'Submersion', 'submersion.db');
    demoPaths = DemoPaths(p.join(tempDir.path, 'support'));
    useFakePathProvider(_FakePathProvider(tempDir.path));
    DatabaseService.instance.resetForTesting();
    DatabaseSecurityService.instance.resetForTesting();
  });

  tearDown(() async {
    try {
      expect(forbiddenReads, 0, reason: 'the logbook was read');
      await DatabaseService.instance.close(strict: true);
    } finally {
      DatabaseService.instance.resetForTesting();
      DatabaseSecurityService.instance.resetForTesting();
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<void> seedDatabase() async {
    Directory(p.dirname(dbPath)).createSync(recursive: true);
    final db = AppDatabase(NativeDatabase(File(dbPath)));
    await db.customSelect('SELECT 1').get();
    await db.close();
  }

  Future<VoiceAnswer> ask({
    Map<String, Object> prefs = const {},
    Future<VoiceAnswer> Function(VoiceQuestion)? answer,
    Duration timeout = const Duration(seconds: 10),
    bool isIOS = false,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final store = await SharedPreferences.getInstance();
    await DatabaseSecurityService.instance.configure(
      prefs: store,
      keyStore: DatabaseSecurityKeyStore(storage: InMemoryKeychain()),
    );
    return answerInBackground(
      VoiceQuestion.lastDive,
      prefs: store,
      demoPaths: demoPaths,
      answer: answer,
      timeout: timeout,
      isIOS: isIOS,
    );
  }

  // Counted, not failed: a throw in here would come back as "unreadable".
  Future<VoiceAnswer> mustNotRead(VoiceQuestion question) async {
    forbiddenReads++;
    return fine;
  }

  void expectClosed() =>
      expect(DatabaseService.instance.databaseOrNull, isNull);

  test('answers from the database and closes it', () async {
    await seedDatabase();
    // A new database has no diver, so the real answerer says so.
    expect((await ask()).kind, VoiceAnswerKind.noDives);
    expectClosed();
    expect(await ask(answer: (_) async => fine), fine);
  });

  test('App Lock answers before anything is located or opened', () async {
    // Demo mode and a missing database would each answer differently.
    Directory(demoPaths.root).createSync(recursive: true);
    final answer = await ask(
      prefs: {'app_lock_enabled': true},
      answer: mustNotRead,
    );
    expect(answer.kind, VoiceAnswerKind.locked);
    expect(File(dbPath).existsSync(), isFalse);
  });

  test('demo mode is not read out as the diver logbook', () async {
    await seedDatabase();
    Directory(demoPaths.root).createSync(recursive: true);
    expect((await ask(answer: mustNotRead)).kind, VoiceAnswerKind.demoMode);
  });

  test('no database is unreadable, and none is created', () async {
    expect((await ask(answer: mustNotRead)).kind, VoiceAnswerKind.unreadable);
    expect(Directory(p.dirname(dbPath)).existsSync(), isFalse);
  });

  test('an empty file from an unfinished first start stays empty', () async {
    File(dbPath).createSync(recursive: true);
    expect((await ask(answer: mustNotRead)).kind, VoiceAnswerKind.unreadable);
    expect(File(dbPath).lengthSync(), 0);
  });

  test('an unsettled restore is unreadable', () async {
    await seedDatabase();
    final marker = File(
      DatabaseService.instance.restoreJournalFor(dbPath).markerPath,
    )..writeAsStringSync('{}');
    expect((await ask(answer: mustNotRead)).kind, VoiceAnswerKind.unreadable);
    // Only the app may settle it.
    expect(marker.existsSync(), isTrue);
  });

  test('a file being swapped is left alone', () async {
    await seedDatabase();
    final swapped = Completer<void>();
    final swap = inDatabaseFileTurn(dbPath, () => swapped.future);
    expect((await ask(answer: mustNotRead)).kind, VoiceAnswerKind.unreadable);
    swapped.complete();
    await swap;
    expect(await ask(answer: (_) async => fine), fine);
  });

  test('a logbook found after the deadline is not opened', () async {
    await seedDatabase();
    final found = Completer<void>();
    useFakePathProvider(_FakePathProvider(tempDir.path, after: found.future));
    final answer = await ask(
      answer: mustNotRead,
      timeout: const Duration(milliseconds: 50),
    );
    expect(answer.kind, VoiceAnswerKind.unreadable);

    found.complete();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(DatabaseService.instance.hasReachedFile, isFalse);
  });

  test('an unreachable chosen folder has its own answer on iOS only', () async {
    final prefs = {
      'db_storage_mode': 'customFolder',
      'db_custom_path': p.join(tempDir.path, 'unreachable'),
    };
    expect(
      (await ask(prefs: prefs, isIOS: true, answer: mustNotRead)).kind,
      VoiceAnswerKind.folderUnreachable,
    );
    expect(
      (await ask(prefs: prefs, answer: mustNotRead)).kind,
      VoiceAnswerKind.unreadable,
    );
    expect(File(dbPath).existsSync(), isFalse);
  });

  test('an encrypted database without its key is locked', () async {
    await seedDatabase();
    final answer = await ask(
      prefs: {'db_encryption_enabled': true},
      answer: mustNotRead,
    );
    expect(answer.kind, VoiceAnswerKind.locked);
  });

  test(
    'an encrypted database its own setting does not know is locked',
    () async {
      // Not a SQLite header, beside the file that holds the key's wrapping.
      File(dbPath)
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.generate(4096, (i) => (i * 37 + 11) % 256));
      await DatabaseSecuritySidecar.write(
        dbPath,
        const KeyslotFile(version: 1, libraryKeyId: 'kid-1', slots: []),
      );
      expect((await ask(answer: mustNotRead)).kind, VoiceAnswerKind.locked);
    },
  );

  test('an answer is given even when the database will not close', () async {
    await seedDatabase();
    final release = Completer<void>();
    addTearDown(
      DatabaseService.instance.addBeforeCloseHook(() => release.future),
    );
    expect(await ask(answer: (_) async => fine), fine);
    expect(DatabaseService.instance.databaseOrNull, isNotNull);
    // A restore may not swap the file before it is closed.
    await expectLater(
      inDatabaseFileTurn(dbPath, () async {}, limit: Duration.zero),
      throwsA(isA<FileSystemException>()),
    );

    // Let that close finish before the next one starts.
    release.complete();
    while (DatabaseService.instance.databaseOrNull != null) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });

  test('a pending upgrade is left for the app to run', () async {
    await seedDatabase();
    const older = AppDatabase.currentSchemaVersion - 1;
    DatabaseService.openRaw(dbPath)
      ..execute('PRAGMA user_version = $older')
      ..close();
    expect(
      (await ask(answer: mustNotRead)).kind,
      VoiceAnswerKind.upgradePending,
    );
    expect(DatabaseService.getStoredSchemaVersion(dbPath), older);
  });

  test('a failed read is unreadable, and the database is closed', () async {
    await seedDatabase();
    final answer = await ask(answer: (_) async => throw StateError('broken'));
    expect(answer.kind, VoiceAnswerKind.unreadable);
    expectClosed();
  });

  test('an answer that never comes is given up on', () async {
    await seedDatabase();
    final answer = await ask(
      answer: (_) => Completer<VoiceAnswer>().future,
      timeout: const Duration(milliseconds: 50),
    );
    expect(answer.kind, VoiceAnswerKind.unreadable);
    expectClosed();
  });
}
