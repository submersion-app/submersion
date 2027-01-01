import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/app/app_exit_guard.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/pop_out/domain/pop_out_frame.dart';
import 'package:submersion/features/pop_out/domain/pop_out_messages.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_host.dart';
import 'package:submersion/features/pop_out/presentation/providers/pop_out_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/fake_pop_out_windows.dart';
import '../../../helpers/test_database.dart';

void main() {
  const mainFrame = PopOutFrame(x: 0, y: 0, width: 1280, height: 900);
  final locked = StateProvider<bool>((_) => false);
  final prefsTrigger = StateProvider<int>((_) => 0);
  final livePrefs = StateProvider<Map<String, Object>>((_) => const {});

  late SharedPreferences prefs;
  late FakePopOutWindows windows;
  late ProviderContainer container;
  late List<bool> otherWindowHolds;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'current_diver_id': 'diver-1',
      kPopOutProfileFrameKey: jsonEncode(
        const PopOutFrame(x: 5, y: 6, width: 700, height: 500).toMap(),
      ),
    });
    prefs = await SharedPreferences.getInstance();
    windows = FakePopOutWindows();
    otherWindowHolds = [];
    container = ProviderContainer(
      overrides: [
        appExitGuardProvider.overrideWithValue(
          AppExitGuard(
            retryExit: () async {},
            preventWindowClose: (_) async {},
            holdForOtherWindows: (hold) async => otherWindowHolds.add(hold),
          ),
        ),
        sharedPreferencesProvider.overrideWithValue(prefs),
        popOutWindowsProvider.overrideWithValue(windows),
        mainWindowFrameProvider.overrideWithValue(() async => mainFrame),
        popOutAppLockedProvider.overrideWith((ref) => ref.watch(locked)),
        popOutPrefsTriggerProvider.overrideWith(
          (ref) => ref.watch(prefsTrigger),
        ),
        popOutLivePrefsProvider.overrideWith((ref) => ref.watch(livePrefs)),
      ],
    );
  });

  // The app root listens to the host for the life of the app, which keeps
  // its own listeners running; a provider nobody listens to is paused.
  setUp(() => container.listen(popOutHostNotifierProvider, (_, _) {}));

  tearDown(() => container.dispose());

  PopOutHost host() => container.read(popOutHostNotifierProvider.notifier);

  Future<void> open({String? diveId = 'dive-1'}) async {
    container.read(mainWindowDiveIdProvider.notifier).state = diveId;
    await host().openOrFocus();
  }

  test(
    'opens with the shown dive, prefs, lock and frames in the launch',
    () async {
      container.read(locked.notifier).state = true;
      await open();

      final launch = windows.opened.single;
      expect(launch.diveId, 'dive-1');
      expect(launch.prefs['current_diver_id'], 'diver-1');
      expect(launch.locked, isTrue);
      expect(launch.mainFrame, mainFrame);
      expect(
        launch.savedFrame,
        const PopOutFrame(x: 5, y: 6, width: 700, height: 500),
      );
      expect(container.read(popOutHostNotifierProvider), isTrue);
    },
  );

  test('second press focuses instead of opening', () async {
    await open();
    await host().openOrFocus();

    expect(windows.opened, hasLength(1));
    expect(windows.channel.sentOf<FocusRequestMessage>(), hasLength(1));
  });

  test('nothing is sent before the pop-out opens', () async {
    container.read(mainWindowDiveIdProvider.notifier).state = 'dive-2';
    container.read(locked.notifier).state = true;
    await container.pump();
    expect(windows.channel.sent, isEmpty);
  });

  test('shown dive changes send showDive', () async {
    await open();
    container.read(mainWindowDiveIdProvider.notifier).state = 'dive-2';
    expect(windows.channel.sentOf<ShowDiveMessage>(), [
      const ShowDiveMessage('dive-2'),
    ]);
  });

  test('diver switch sends a prefs snapshot', () async {
    await open();
    await prefs.setString('current_diver_id', 'diver-2');
    container.read(prefsTrigger.notifier).state++;
    await container.pump();

    final sent = windows.channel.sentOf<PrefsMessage>().single;
    expect(sent.values['current_diver_id'], 'diver-2');
  });

  test('lock change sends lock', () async {
    await open();
    container.read(locked.notifier).state = true;
    await container.pump();
    expect(windows.channel.sentOf<LockMessage>(), [const LockMessage(true)]);
  });

  test('frame message is saved to prefs', () async {
    await open();
    const frame = PopOutFrame(x: 1, y: 2, width: 3, height: 4);
    windows.channel.deliver(const FrameMessage(frame));
    await pumpEventQueue();
    expect(
      PopOutFrame.fromMap(jsonDecode(prefs.getString(kPopOutProfileFrameKey)!)),
      frame,
    );
  });

  test('focus report updates popOutFocusedProvider', () async {
    await open();
    windows.channel.deliver(const FocusReportMessage(true));
    expect(container.read(popOutFocusedProvider), isTrue);
    windows.channel.deliver(const FocusReportMessage(false));
    expect(container.read(popOutFocusedProvider), isFalse);
  });

  test('inbound cursor lands in popOutInboundCursorProvider, not echoed', () {
    fakeAsync((async) {
      open();
      async.flushMicrotasks();
      windows.channel.deliver(const CursorMessage('dive-1', 300));
      expect(
        container.read(popOutInboundCursorProvider)?.message,
        const CursorMessage('dive-1', 300),
      );
      // The main window's cursor moves to it and reports back: dropped.
      host().sendCursor('dive-1', 300);
      async.elapse(const Duration(milliseconds: 50));
      expect(windows.channel.sentOf<CursorMessage>(), isEmpty);
      // The diver then scrubs on: sent, coalesced to the last position.
      host()
        ..sendCursor('dive-1', 301)
        ..sendCursor('dive-1', 302);
      async.elapse(const Duration(milliseconds: 50));
      expect(windows.channel.sentOf<CursorMessage>(), [
        const CursorMessage('dive-1', 302),
      ]);
    });
  });

  test('closed message marks the host closed and stops sending', () async {
    await open();
    windows.channel.deliver(const ClosedMessage());
    expect(container.read(popOutHostNotifierProvider), isFalse);
    container.read(mainWindowDiveIdProvider.notifier).state = 'dive-9';
    expect(windows.channel.sentOf<ShowDiveMessage>(), isEmpty);
    // Opening again opens a new window.
    await host().openOrFocus();
    expect(windows.opened, hasLength(2));
  });

  test('each opening talks on a channel of its own', () async {
    // The window plugin pairs two engines per channel name and may still
    // hold a closed pop-out's half, so a reused name would leave a reopened
    // pop-out deaf (#5078).
    await open();
    windows.channel.deliver(const ClosedMessage());
    await host().openOrFocus();

    expect(windows.opened, hasLength(2));
    final names = windows.opened.map((l) => l.channel).toList();
    expect(names[0], isNotEmpty);
    expect(names[0], isNot(names[1]));
    expect(windows.channelNames, names);
  });

  test('database close closes the pop-out', () async {
    final db = await setUpTestDatabase();
    addTearDown(DatabaseService.instance.resetForTesting);
    expect(db, isNotNull);
    await open();

    await DatabaseService.instance.close();

    expect(windows.channel.sentOf<CloseMessage>(), hasLength(1));
    expect(container.read(popOutHostNotifierProvider), isFalse);
  });

  test('dispose closes the pop-out', () async {
    await open();
    container.dispose();
    expect(windows.channel.sentOf<CloseMessage>(), hasLength(1));
    // tearDown disposes again: harmless.
  });

  group('review round fixes', () {
    test(
      'the exit guard holds the main window while the pop-out is open',
      () async {
        await open();
        windows.channel.deliver(const ClosedMessage());
        await pumpEventQueue();
        expect(otherWindowHolds, [true, false]);
      },
    );

    test(
      'opens focused, so the main window losing focus is no leave',
      () async {
        await open();
        expect(container.read(popOutFocusedProvider), isTrue);
      },
    );

    test('a second press while opening opens one window', () async {
      container.read(mainWindowDiveIdProvider.notifier).state = 'dive-1';
      await Future.wait([host().openOrFocus(), host().openOrFocus()]);
      expect(windows.opened, hasLength(1));
    });

    test('a failed open rolls back', () async {
      windows.failNextOpen = true;
      await expectLater(host().openOrFocus(), throwsA(anything));
      expect(container.read(popOutHostNotifierProvider), isFalse);
      // Hold changes apply in order, so the release lands after the hold.
      await pumpEventQueue();
      expect(otherWindowHolds.last, isFalse);
      // And the next press opens normally.
      await host().openOrFocus();
      expect(windows.opened, hasLength(1));
    });

    test('a press when the window is gone opens a new one', () async {
      await open();
      windows.open = false; // Closed without telling us.
      await host().openOrFocus();
      expect(windows.opened, hasLength(2));
    });

    test('close waits for the pop-out to report closed', () async {
      await open();
      var done = false;
      final closing = host().close().then((_) => done = true);
      await pumpEventQueue();
      expect(windows.channel.sentOf<CloseMessage>(), hasLength(1));
      expect(done, isFalse);
      windows.channel.deliver(const ClosedMessage());
      await closing;
      expect(done, isTrue);
    });

    test('close gives up waiting after its limit', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        var done = false;
        host().close().then((_) => done = true);
        async.elapse(const Duration(seconds: 2));
        expect(done, isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(done, isTrue);
        expect(container.read(popOutHostNotifierProvider), isFalse);
      });
    });

    test('close does not wait for a pop-out that is gone', () {
      // macOS closes the pop-out with the main window directly, skipping its
      // close sequence; the quit that follows must not wait for it.
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        windows.open = false;
        var done = false;
        host().close().then((_) => done = true);
        async.flushMicrotasks();
        expect(done, isTrue);
        expect(container.read(popOutHostNotifierProvider), isFalse);
      });
    });

    test('the prefs sent carry the live zoom and profile settings', () async {
      // The main window changes these before it writes them, and a zoom
      // slider's commit repeats its last preview: the stored prefs lag.
      container.read(livePrefs.notifier).state = {'display_zoom': 1.1};
      await open();
      expect(windows.opened.single.prefs['display_zoom'], 1.1);

      container.read(livePrefs.notifier).state = {'display_zoom': 1.25};
      container.read(prefsTrigger.notifier).state++;
      await container.pump();

      expect(prefs.getDouble('display_zoom'), isNull);
      expect(
        windows.channel.sentOf<PrefsMessage>().last.values['display_zoom'],
        1.25,
      );
    });

    test('an unchanged prefs snapshot is not sent again', () async {
      await open();
      container.read(prefsTrigger.notifier).state++;
      await container.pump();
      expect(windows.channel.sentOf<PrefsMessage>(), isEmpty);
      await prefs.setString('current_diver_id', 'diver-2');
      container.read(prefsTrigger.notifier).state++;
      await container.pump();
      expect(windows.channel.sentOf<PrefsMessage>(), hasLength(1));
    });

    test('ready replays the dive, lock and prefs', () async {
      await open();
      container.read(locked.notifier).state = true;
      await container.pump();
      windows.channel.sent.clear();
      windows.channel.deliver(const ReadyMessage());
      expect(windows.channel.sentOf<ShowDiveMessage>(), [
        const ShowDiveMessage('dive-1'),
      ]);
      expect(windows.channel.sentOf<LockMessage>(), [const LockMessage(true)]);
      expect(windows.channel.sentOf<PrefsMessage>(), hasLength(1));
    });

    test('a refused write in the pop-out is logged here', () async {
      await open();
      windows.channel.deliver(const RefusedWriteMessage('UPDATE x SET y = 1'));
      expect(container.read(popOutHostNotifierProvider), isTrue);
    });
  });

  group('media moments', () {
    // Cursor and dive messages, in the order sent.
    List<PopOutMessage> moves() => windows.channel.sent
        .where((m) => m is CursorMessage || m is ShowDiveMessage)
        .toList();

    String? shownDive() => container.read(mainWindowDiveIdProvider);

    // The reporter that owns the moments sent.
    final viewer = Object();

    test('a media moment switches the shown dive and sends its cursor', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host().showMediaMoment(viewer, 'dive-2', 750);
        async.elapse(const Duration(milliseconds: 20));
        expect(moves(), [
          const ShowDiveMessage('dive-2'),
          const CursorMessage('dive-2', 750),
        ]);
      });
    });

    test('paging to another dive clears the old dive before switching', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host().showMediaMoment(viewer, 'dive-2', 750);
        async.elapse(const Duration(milliseconds: 20));
        host().showMediaMoment(viewer, 'dive-3', 60);
        async.elapse(const Duration(milliseconds: 20));
        expect(moves(), [
          const ShowDiveMessage('dive-2'),
          const CursorMessage('dive-2', 750),
          const CursorMessage('dive-2', null),
          const ShowDiveMessage('dive-3'),
          const CursorMessage('dive-3', 60),
        ]);
      });
    });

    test('an item with no dive clears the cursor and keeps the dive', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host().showMediaMoment(viewer, 'dive-2', 750);
        async.elapse(const Duration(milliseconds: 20));
        host().showMediaMoment(viewer, null, null);
        async.elapse(const Duration(milliseconds: 20));
        expect(
          windows.channel.sentOf<CursorMessage>().last,
          const CursorMessage('dive-2', null),
        );
        expect(shownDive(), 'dive-2');
      });
    });

    test('ending restores the dive and clears the cursor, '
        'discarding a pending one', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host().showMediaMoment(viewer, 'dive-2', 750);
        async.elapse(const Duration(milliseconds: 20));
        host()
          ..showMediaMoment(viewer, 'dive-2', 751)
          ..endMediaMoment(viewer, restore: true);
        async.elapse(const Duration(milliseconds: 20));
        expect(windows.channel.sentOf<CursorMessage>(), [
          const CursorMessage('dive-2', 750),
          const CursorMessage('dive-2', null),
        ]);
        expect(
          windows.channel.sentOf<ShowDiveMessage>().last,
          const ShowDiveMessage('dive-1'),
        );
        expect(shownDive(), 'dive-1');
      });
    });

    test('a later session remembers the dive shown then', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host()
          ..showMediaMoment(viewer, 'dive-2', 750)
          ..endMediaMoment(viewer, restore: true);
        container.read(mainWindowDiveIdProvider.notifier).state = 'dive-4';
        host()
          ..showMediaMoment(viewer, 'dive-2', 10)
          ..endMediaMoment(viewer, restore: true);
        async.elapse(const Duration(milliseconds: 20));
        expect(shownDive(), 'dive-4');
      });
    });

    test('another viewer takes the session over and keeps the dive to put '
        'back; the first one ends nothing', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        final over = Object();
        host()
          ..showMediaMoment(viewer, 'dive-2', 750)
          ..showMediaMoment(over, 'dive-3', 60)
          ..endMediaMoment(viewer, restore: true);
        async.elapse(const Duration(milliseconds: 20));
        expect(shownDive(), 'dive-3');
        expect(
          windows.channel.sentOf<CursorMessage>().last,
          const CursorMessage('dive-3', 60),
        );
        host().endMediaMoment(over, restore: true);
        expect(shownDive(), 'dive-1');
      });
    });

    test('an end without restore leaves the shown dive alone', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host().showMediaMoment(viewer, 'dive-2', 750);
        async.elapse(const Duration(milliseconds: 20));
        // A dive's page opened over the viewer shows its own dive.
        container.read(mainWindowDiveIdProvider.notifier).state = 'dive-5';
        host().endMediaMoment(viewer, restore: false);
        expect(shownDive(), 'dive-5');
        expect(
          windows.channel.sentOf<CursorMessage>().last,
          const CursorMessage('dive-2', null),
        );
      });
    });

    test('a first item with no dive leaves the main window\'s cursor', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        // The followed dive's cursor mirrors the main window's own chart,
        // and a pinned pop-out may show it: no moment of this item is
        // there to clear.
        host().showMediaMoment(viewer, null, null);
        async.elapse(const Duration(milliseconds: 20));
        expect(windows.channel.sentOf<CursorMessage>(), isEmpty);
        expect(shownDive(), 'dive-1');
      });
    });

    test('an unsynced item clears a cursor the pop-out moved since', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host().showMediaMoment(viewer, 'dive-2', null);
        async.elapse(const Duration(milliseconds: 20));
        windows.channel.deliver(const CursorMessage('dive-2', 800));
        // Paging to another unsynced item of the same dive.
        host().showMediaMoment(viewer, 'dive-2', null);
        async.elapse(const Duration(milliseconds: 20));
        expect(windows.channel.sentOf<CursorMessage>(), [
          const CursorMessage('dive-2', null),
          const CursorMessage('dive-2', null),
        ]);
      });
    });

    test('a clear goes out even after the pop-out moved the cursor', () {
      fakeAsync((async) {
        open();
        async.flushMicrotasks();
        host().showMediaMoment(viewer, 'dive-2', null);
        async.elapse(const Duration(milliseconds: 20));
        // The diver scrubs the pop-out; no main-window chart echoes it.
        windows.channel.deliver(const CursorMessage('dive-2', 800));
        host().showMediaMoment(viewer, 'dive-3', 60);
        async.elapse(const Duration(milliseconds: 20));
        expect(windows.channel.sentOf<CursorMessage>(), [
          const CursorMessage('dive-2', null),
          const CursorMessage('dive-2', null),
          const CursorMessage('dive-3', 60),
        ]);
      });
    });

    test('media moments do nothing while the pop-out is closed', () {
      container.read(mainWindowDiveIdProvider.notifier).state = 'dive-1';
      host()
        ..showMediaMoment(viewer, 'dive-2', 750)
        ..endMediaMoment(viewer, restore: true);
      expect(windows.channel.sent, isEmpty);
      expect(shownDive(), 'dive-1');
    });
  });
}
