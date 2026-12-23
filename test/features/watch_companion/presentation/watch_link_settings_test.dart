import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/watch_companion/presentation/providers/watch_link_providers.dart';

/// Which diver the watch belongs to on this device (issue #637).
void main() {
  late SharedPreferences prefs;
  final existing = <String>{'a', 'b'};

  WatchLinkSettingsNotifier notifier() {
    final notifier = WatchLinkSettingsNotifier(
      prefs,
      diverExists: (id) async => existing.contains(id),
    );
    addTearDown(notifier.dispose);
    return notifier;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    existing
      ..clear()
      ..addAll({'a', 'b'});
  });

  test('is off until a diver turns it on', () {
    expect(notifier().state, isNull);
  });

  test('turning it on binds that diver, across a relaunch', () async {
    await notifier().enable('a');

    expect(prefs.getString(WatchLinkSettingsNotifier.prefsKey), 'a');
    expect(notifier().state, 'a');
  });

  test('turning it off forgets the diver', () async {
    final n = notifier();
    await n.enable('a');
    await n.disable();

    expect(n.state, isNull);
    expect(notifier().state, isNull);
  });

  test('another diver turning it on takes the watch over', () async {
    final n = notifier();
    await n.enable('a');
    await n.enable('b');

    expect(n.state, 'b');
    expect(notifier().state, 'b');
  });

  test('quick changes are saved in the order they were made', () async {
    final n = notifier();
    final writes = [n.enable('a'), n.disable(), n.enable('b')];
    await Future.wait(writes);

    expect(prefs.getString(WatchLinkSettingsNotifier.prefsKey), 'b');
  });

  test('a diver who no longer exists turns the link off', () async {
    final n = notifier();
    await n.enable('a');
    existing.remove('a');

    await n.verifyBoundDiver();

    expect(n.state, isNull);
    expect(prefs.getString(WatchLinkSettingsNotifier.prefsKey), isNull);
  });

  test('a diver who still exists keeps the link', () async {
    final n = notifier();
    await n.enable('a');

    await n.verifyBoundDiver();

    expect(n.state, 'a');
  });

  test('a change made during the check is kept', () async {
    final gate = Completer<bool>();
    final n = WatchLinkSettingsNotifier(
      prefs,
      diverExists: (id) => id == 'gone' ? gate.future : Future.value(true),
    );
    addTearDown(n.dispose);
    await n.enable('gone');

    final check = n.verifyBoundDiver();
    await n.enable('b');
    gate.complete(false);
    await check;

    expect(n.state, 'b');
  });
}
