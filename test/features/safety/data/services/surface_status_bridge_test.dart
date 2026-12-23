import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

  const bridge = MethodChannelSurfaceStatusBridge(isPlatformSupported: true);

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

  test('contains a missing handler', () => expectNothingThere(bridge));

  test('makes no call off iOS', () async {
    answer((call) => true);
    await expectNothingThere(
      const MethodChannelSurfaceStatusBridge(isPlatformSupported: false),
    );
    expect(calls, isEmpty);
  });
}
