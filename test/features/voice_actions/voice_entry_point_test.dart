import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/voice_actions/voice_entry_point.dart';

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
}
