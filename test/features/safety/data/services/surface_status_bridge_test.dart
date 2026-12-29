import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/safety/data/services/surface_status_bridge.dart';
import 'package:submersion/features/safety/domain/services/live_activity_decision.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(MethodChannelSurfaceStatusBridge.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final staleAt = DateTime.utc(2026, 12, 24, 19, 20);
  late List<MethodCall> calls;

  void answer(Object? Function(MethodCall call) reply) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return reply(call);
    });
  }

  setUp(() => calls = []);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  late MethodChannelSurfaceStatusBridge bridge;
  setUp(
    () => bridge = MethodChannelSurfaceStatusBridge(isPlatformSupported: true),
  );

  test('sends each call with its arguments', () async {
    answer((call) => true);

    expect(await bridge.publish('p'), isTrue);
    expect(await bridge.start('p', staleAt: staleAt), isTrue);
    await bridge.update('p', staleAt: staleAt);
    await bridge.end();

    final arguments = {
      'payload': 'p',
      'staleAtMs': staleAt.millisecondsSinceEpoch,
    };
    expect(calls.map((call) => [call.method, call.arguments]).toList(), [
      [
        'publish',
        {'payload': 'p'},
      ],
      ['start', arguments],
      ['update', arguments],
      ['end', null],
    ]);
  });

  test('reads the names iOS answers with', () async {
    answer((call) => call.method == 'support' ? 'offInSettings' : 'ended');

    expect(await bridge.support(), LiveActivitySupport.offInSettings);
    expect(await bridge.presence(), LiveActivityPresence.ended);
  });

  test('takes a name it does not know for nothing there', () async {
    answer((call) => 'later');

    expect(await bridge.support(), LiveActivitySupport.unsupported);
    expect(await bridge.presence(), LiveActivityPresence.none);
  });

  Future<void> expectNothingThere(SurfaceStatusBridge bridge) async {
    expect(await bridge.support(), LiveActivitySupport.unsupported);
    expect(await bridge.presence(), LiveActivityPresence.none);
    expect(await bridge.publish('p'), isFalse);
    expect(await bridge.start('p'), isFalse);
    await bridge.update('p');
    await bridge.end();
  }

  test('contains an error from iOS', () async {
    answer((call) => throw PlatformException(code: 'noAppGroup'));
    await expectNothingThere(bridge);
  });

  test('logs a call that keeps failing once, until it works again', () async {
    final warnings = <String>[];
    final subscription = LoggerService.logStream.listen(
      (entry) => warnings.add(entry.message),
    );
    addTearDown(subscription.cancel);
    var fails = true;
    answer((call) => fails ? throw PlatformException(code: 'no') : true);

    await bridge.publish('p');
    await bridge.publish('p');
    await pumpEventQueue();
    expect(warnings, hasLength(1));

    fails = false;
    await bridge.publish('p');
    fails = true;
    await bridge.publish('p');
    await pumpEventQueue();
    expect(warnings, hasLength(2));
  });

  test('contains a missing handler', () => expectNothingThere(bridge));

  test('makes no call off iOS', () async {
    answer((call) => true);
    await expectNothingThere(
      MethodChannelSurfaceStatusBridge(isPlatformSupported: false),
    );
    expect(calls, isEmpty);
  });
}
