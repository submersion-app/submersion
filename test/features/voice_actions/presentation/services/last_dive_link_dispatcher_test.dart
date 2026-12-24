import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/cylinder_passports/presentation/services/passport_link_dispatcher.dart';
import 'package:submersion/features/voice_actions/presentation/services/last_dive_link_dispatcher.dart';

class _FakeSource implements IncomingLinkSource {
  final controller = StreamController<String>.broadcast();
  @override
  Stream<String> get links => controller.stream;
}

void main() {
  late _FakeSource source;
  late int opened;

  setUp(() {
    source = _FakeSource();
    opened = 0;
  });
  tearDown(() => source.controller.close());

  LastDiveLinkDispatcher dispatcher({
    Future<void> Function()? open,
    DateTime Function()? clock,
  }) {
    final d = LastDiveLinkDispatcher(
      source: source,
      open: open ?? () async => opened++,
      clock: clock,
    )..start();
    addTearDown(d.dispose);
    return d;
  }

  test('opens once for a link that arrives twice', () async {
    var now = DateTime(2026);
    dispatcher(clock: () => now).setReady(true);
    source.controller
      ..add(lastDiveLink)
      ..add(lastDiveLink);
    await pumpEventQueue();
    expect(opened, 1);
    now = now.add(const Duration(seconds: 3));
    source.controller.add(lastDiveLink);
    await pumpEventQueue();
    expect(opened, 2);
  });

  test('a phone clock set back does not hold up the next request', () async {
    var now = DateTime(2026, 1, 1, 12);
    dispatcher(clock: () => now).setReady(true);
    source.controller.add(lastDiveLink);
    await pumpEventQueue();
    now = now.subtract(const Duration(hours: 1));
    source.controller.add(lastDiveLink);
    await pumpEventQueue();
    expect(opened, 2);
  });

  test('waits until the app can show a dive, then opens once', () async {
    final d = dispatcher();
    source.controller.add(lastDiveLink);
    await pumpEventQueue();
    expect(opened, 0);
    d
      ..setReady(true)
      ..setReady(false)
      ..setReady(true);
    await pumpEventQueue();
    expect(opened, 1);
  });

  test('leaves every other link alone', () async {
    dispatcher().setReady(true);
    source.controller
      ..add('https://submersion.app/c?abc')
      ..add('https://submersion.app/b#abc')
      ..add('submersion://c?abc')
      ..add('submersion://last-dive-of-someone')
      ..add('not a link %');
    await pumpEventQueue();
    expect(opened, 0);
  });

  test('takes the forms a system may rewrite the link to', () async {
    var now = DateTime(2026);
    dispatcher(clock: () => now).setReady(true);
    for (final form in ['submersion://last-dive/', 'SUBMERSION://Last-Dive']) {
      source.controller.add(form);
      await pumpEventQueue();
      now = now.add(const Duration(seconds: 3));
    }
    expect(opened, 2);
  });

  test('a link that cannot be read does not stop the next one', () async {
    dispatcher().setReady(true);
    source.controller
      ..addError(const FormatException('bad link'))
      ..add(lastDiveLink);
    await pumpEventQueue();
    expect(opened, 1);
  });

  test('a failed open does not stop the next link', () async {
    var now = DateTime(2026);
    dispatcher(
      clock: () => now,
      open: () async {
        if (++opened == 1) throw StateError('no database');
      },
    ).setReady(true);
    source.controller.add(lastDiveLink);
    await pumpEventQueue();
    now = now.add(const Duration(seconds: 3));
    source.controller.add(lastDiveLink);
    await pumpEventQueue();
    expect(opened, 2);
  });
}
