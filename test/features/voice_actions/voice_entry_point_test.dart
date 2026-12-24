import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/features/voice_actions/voice_entry_point.dart';

import '../../helpers/fake_path_provider.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.support);
  final String? support;

  @override
  Future<String?> getApplicationSupportPath() async => support;
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(voiceActionsChannel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(voiceActionsChannel, null));

  test('a locked phone gets the locked sentence', () async {
    await voiceActionMain([deviceLockedArgument]);
    expect(calls.single.method, 'answer');
    expect(calls.single.arguments, {
      'kind': 'locked',
      'text': 'Submersion is locked. Open the app to see your dives.',
    });
  });

  test('an unknown or missing question still gets one answer', () async {
    await voiceActionMain(['nope']);
    await voiceActionMain([]);
    expect(calls.map((c) => (c.arguments as Map)['kind']), [
      'unreadable',
      'unreadable',
    ]);
  });

  group('a question', () {
    late Directory support;
    var isolated = 0;

    setUp(() {
      isolated = 0;
      support = Directory.systemTemp.createTempSync('voice-entry-');
      SharedPreferences.setMockInitialValues({'app_lock_enabled': true});
      final level = LoggerService.minimumFileLevel;
      addTearDown(() async {
        await LoggerService.flushPendingWrites();
        LoggerService.setFileService(null);
        LoggerService.setMinimumFileLevel(level);
        support.deleteSync(recursive: true);
      });
    });

    Future<VoiceAnswer> ask({Object? isolationError}) => answerVoiceArgument(
      'last_dive',
      isolate: () async {
        isolated++;
        if (isolationError != null) throw isolationError;
      },
    );

    test('is answered from this phone\'s settings, and logged', () async {
      useFakePathProvider(_FakePathProvider(support.path));
      expect((await ask()).kind, VoiceAnswerKind.locked);
      expect(isolated, 1);
      expect(LoggerService.keeps(LogLevel.error), isTrue);
    });

    test('goes unread when the isolated folder cannot be set up', () async {
      useFakePathProvider(_FakePathProvider(support.path));
      final answer = await ask(isolationError: StateError('no folder'));
      expect(answer.kind, VoiceAnswerKind.unreadable);
      expect(LoggerService.keeps(LogLevel.error), isFalse);
    });

    test('still gets a sentence when the phone gives no folder', () async {
      useFakePathProvider(_FakePathProvider(null));
      expect((await ask()).kind, VoiceAnswerKind.unreadable);
    });
  });
}
