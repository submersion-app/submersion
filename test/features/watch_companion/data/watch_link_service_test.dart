import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/watch_companion/data/services/watch_link_service.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_phone_state.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_site_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.submersion/watch_link');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late MethodChannelWatchLinkService service;
  Object? Function(MethodCall call)? answer;

  setUp(() {
    calls = [];
    answer = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return answer?.call(call);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    service = MethodChannelWatchLinkService(channel: channel);
    addTearDown(service.dispose);
  });

  Future<void> nativeCalls(String method, [Object? arguments]) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, arguments)),
      (_) {},
    );
    await pumpEventQueue();
  }

  const entered = '{"action":"entered","at":1798000000000,"id":"e1","v":1}';
  const surfaced =
      '{"action":"surfaced","at":1798002400000,"enteredId":"e1",'
      '"id":"s1","v":1}';

  test('status reads the native answer', () async {
    answer = (_) => {'supported': true, 'paired': true, 'appInstalled': false};

    expect(
      await service.status(),
      const WatchLinkStatus(supported: true, paired: true, appInstalled: false),
    );
  });

  test('status is unsupported where nothing answers', () async {
    messenger.setMockMethodCallHandler(channel, null);

    expect(await service.status(), WatchLinkStatus.unsupported);
    expect(await service.pendingMarks(), isEmpty);
    expect(await service.takeSitesRequest(), isFalse);
  });

  test('status is unsupported when the native side fails', () async {
    answer = (_) => throw PlatformException(code: 'boom');

    expect(await service.status(), WatchLinkStatus.unsupported);
  });

  test('pending marks come oldest first', () async {
    answer = (call) => call.method == 'pendingMarks'
        ? [
            {'id': 'e1', 'json': entered},
            {'id': 's1', 'json': surfaced},
          ]
        : null;

    final marks = await service.pendingMarks();

    expect(marks.map((m) => m.id), ['e1', 's1']);
    expect(calls.where((c) => c.method == 'ackMarks'), isEmpty);
  });

  test('an unreadable mark is dropped and the rest kept in order', () async {
    answer = (call) => call.method == 'pendingMarks'
        ? [
            {'id': 'e1', 'json': entered},
            {'id': 'bad', 'json': '{"v":9}'},
            {'id': 'worse', 'json': 'not json'},
            {'id': 's1', 'json': surfaced},
          ]
        : null;

    final marks = await service.pendingMarks();

    expect(marks.map((m) => m.id), ['e1', 's1']);
    final ack = calls.singleWhere((c) => c.method == 'ackMarks');
    expect(ack.arguments, ['bad', 'worse']);
  });

  test('acknowledging nothing calls nothing', () async {
    await service.ackMarks(const []);
    expect(calls, isEmpty);

    await service.ackMarks(const ['e1']);
    expect(calls.single.method, 'ackMarks');
    expect(calls.single.arguments, ['e1']);
  });

  test('a state goes out as its JSON text', () async {
    final state = WatchPhoneState(
      enabled: true,
      diverName: 'Alex',
      computedAt: DateTime.utc(2026, 12, 23, 20),
      noFlyPreset: NoFlyPreset.standard,
      distanceUnit: DistanceUnit.kilometers,
      timeFormat: TimeFormat.twentyFourHour,
      sitesHash: 'abc',
    );

    await service.pushState(state);

    expect(calls.single.method, 'pushState');
    expect(calls.single.arguments, state.toJsonString());
  });

  test('a site list goes out with its hash', () async {
    final catalog = WatchSiteCatalog(const []);

    await service.sendSites(catalog);

    expect(calls.single.method, 'sendSites');
    expect(calls.single.arguments, {
      'json': catalog.toJsonString(),
      'hash': catalog.hash,
    });
  });

  test('the watch asking for sites is taken once', () async {
    answer = (call) => call.method == 'takeSitesRequest' ? true : null;
    expect(await service.takeSitesRequest(), isTrue);
  });

  test('native events reach their streams', () async {
    final statuses = <WatchLinkStatus>[];
    var inbox = 0;
    final subs = <StreamSubscription<Object?>>[
      service.statusChanges.listen(statuses.add),
      service.inboxChanges.listen((_) => inbox++),
    ];
    addTearDown(() async {
      for (final sub in subs) {
        await sub.cancel();
      }
    });

    await nativeCalls('onStatus', {
      'supported': true,
      'paired': true,
      'appInstalled': true,
    });
    await nativeCalls('onInbox');
    await nativeCalls('onInbox');
    await nativeCalls('somethingNew');

    expect(statuses, [
      const WatchLinkStatus(supported: true, paired: true, appInstalled: true),
    ]);
    expect(inbox, 2);
  });
}
