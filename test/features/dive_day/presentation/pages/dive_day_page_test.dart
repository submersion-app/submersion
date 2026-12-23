import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_day/presentation/providers/dive_day_providers.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_tap_guard.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../../dive_day_test_support.dart';

Finder _button(String label) => find.widgetWithText(DiveDayActionButton, label);

/// The Dive day page and its three plain steps (#6052).
void main() {
  // One test swaps the geolocator again part-way through; put the real one
  // back whatever a test leaves.
  final defaultGeolocator = GeolocatorPlatform.instance;
  tearDown(() => GeolocatorPlatform.instance = defaultGeolocator);

  group('Ready', () {
    testWidgets('with nothing going on: Start dive day, and a smaller '
        'Entered water', (tester) async {
      await pumpDiveDay(tester);

      expect(find.text('Dive day'), findsOneWidget);
      expect(find.text('Not recording'), findsOneWidget);
      final start = tester.getSize(_button('Start dive day'));
      final enter = tester.getSize(_button('Entered water'));
      expect(start.height, greaterThanOrEqualTo(kDiveDayPrimaryMinHeight));
      expect(enter.height, lessThan(start.height));
      expect(find.text('End dive day'), findsNothing);
    });

    testWidgets('Start dive day starts the recording and moves on', (
      tester,
    ) async {
      final day = await pumpDiveDay(tester);

      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();

      expect(day.recorder.log, ['start']);
      expect(find.text('Start dive day'), findsNothing);
      expect(_button('Entered water'), findsOneWidget);
      expect(_button('End dive day'), findsOneWidget);
    });

    testWidgets('location off keeps Ready and shows a lasting notice', (
      tester,
    ) async {
      final day = await pumpDiveDay(
        tester,
        geolocator: FakeDayGeolocator(serviceOn: false),
      );

      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();

      expect(day.recorder.log, isEmpty);
      expect(_button('Start dive day'), findsOneWidget);
      expect(find.textContaining('Location is off'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('permission denied says so, and a later start that works '
        'clears it', (tester) async {
      await pumpDiveDay(
        tester,
        geolocator: FakeDayGeolocator(
          permission: LocationPermission.deniedForever,
        ),
      );

      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();
      expect(find.textContaining('may not use your location'), findsOneWidget);

      GeolocatorPlatform.instance = FakeDayGeolocator();
      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();
      expect(find.textContaining('may not use your location'), findsNothing);
    });

    testWidgets('a recording that cannot start says so and stays on Ready', (
      tester,
    ) async {
      final day = await pumpDiveDay(tester);
      day.recorder.failStart = true;

      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
      expect(_button('Start dive day'), findsOneWidget);

      // The button comes back, and a start that works moves on.
      day.recorder.failStart = false;
      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();
      expect(day.recorder.log, ['start']);
      expect(_button('End dive day'), findsOneWidget);
    });

    testWidgets('the smaller Entered water marks a dive with location off', (
      tester,
    ) async {
      final day = await pumpDiveDay(
        tester,
        geolocator: FakeDayGeolocator(serviceOn: false),
      );

      await tester.tap(_button('Entered water'));
      await tester.pumpAndSettle();

      expect(day.marks.calls, ['entered:a']);
      expect(_button('Surfaced'), findsOneWidget);
    });

    testWidgets('a smaller Entered water that cannot be saved says so', (
      tester,
    ) async {
      final day = await pumpDiveDay(tester);
      day.marks.fail = true;

      await tester.tap(_button('Entered water'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(day.marks.calls, ['entered:a']);
      expect(find.text('That could not be saved. Try again.'), findsOneWidget);
    });

    testWidgets('with dives today it shows the summary, and the download '
        'opens the dive computers', (tester) async {
      await pumpDiveDay(
        tester,
        dives: [
          dayDive(
            'a',
            entry: wall(9),
            exit: wall(10),
            entryLocation: const GeoPoint(24.95, -80.45),
          ),
          dayDive('b', entry: wall(11), exit: wall(12), isDraft: false),
        ],
      );

      expect(find.text('Dives'), findsOneWidget);
      expect(find.text('With position'), findsOneWidget);
      expect(find.text('Awaiting download'), findsOneWidget);
      expect(find.text('Dive 1'), findsOneWidget);
      expect(find.text('Dive 2'), findsOneWidget);

      await tester.tap(find.text('Download from dive computer'));
      await tester.pumpAndSettle();
      expect(find.text('dive computers page'), findsOneWidget);
    });

    testWidgets('with no dive today there is no list and no summary', (
      tester,
    ) async {
      await pumpDiveDay(tester);

      expect(find.text('Awaiting download'), findsNothing);
      expect(find.textContaining('Dive 1'), findsNothing);
    });
  });

  group('Between dives', () {
    testWidgets('Entered water marks the current diver', (tester) async {
      final day = await pumpDiveDay(tester, recording: true);

      expect(find.textContaining('214'), findsOneWidget);
      final enter = tester.getSize(_button('Entered water'));
      expect(enter.height, greaterThanOrEqualTo(kDiveDayPrimaryMinHeight));

      await tester.tap(_button('Entered water'));
      await tester.pumpAndSettle();

      expect(day.marks.calls, ['entered:a']);
      expect(day.recorder.log, isEmpty);
      expect(_button('Surfaced'), findsOneWidget);
    });

    testWidgets('two quick taps mark once', (tester) async {
      final day = await pumpDiveDay(tester, recording: true);
      day.marks.gate = Completer<void>();

      await tester.tap(_button('Entered water'));
      await tester.pump();
      await tester.tap(_button('Entered water'), warnIfMissed: false);
      await tester.pump();
      day.marks.gate!.complete();
      await tester.pumpAndSettle();

      expect(day.marks.calls, ['entered:a']);
    });

    testWidgets('leaving the page while a mark is still being saved logs '
        'no failure: the mark itself went through', (tester) async {
      for (final (recording, open, label, mark) in [
        (true, null, 'Entered water', 'entered:a'),
        (true, dayDive('open', entry: wall(14)), 'Surfaced', 'surfaced'),
        // From Ready, where the recording is started first.
        (false, null, 'Entered water', 'entered:a'),
      ]) {
        final day = await pumpDiveDay(tester, recording: recording, open: open);
        day.marks.gate = Completer<void>();
        final failures = <LogEntry>[];
        final logged = LoggerService.logStream
            .where((entry) => entry.level == LogLevel.error)
            .listen(failures.add);
        addTearDown(() => unawaited(logged.cancel()));

        await tester.tap(_button(label));
        await tester.pump();
        await tester.pump();
        expect(day.marks.calls, [mark], reason: label);
        // As a tap on the navigation bar: the page is replaced.
        day.router.go('/dives/elsewhere');
        await tester.pumpAndSettle();
        day.marks.gate!.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: label);
        expect(
          failures.map((entry) => entry.message),
          isEmpty,
          reason: '$label, recording: $recording',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a mark that throws shows a message and leaves the button '
        'usable', (tester) async {
      final day = await pumpDiveDay(tester, recording: true);
      day.marks.fail = true;

      await tester.tap(_button('Entered water'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('That could not be saved. Try again.'), findsOneWidget);

      day.marks.fail = false;
      await tester.tap(_button('Entered water'));
      await tester.pumpAndSettle();
      expect(day.marks.calls, ['entered:a', 'entered:a']);
      expect(_button('Surfaced'), findsOneWidget);
    });

    testWidgets('shows how long since the last surfacing', (tester) async {
      await pumpDiveDay(
        tester,
        recording: true,
        now: wall(10, 47),
        dives: [dayDive('a', entry: wall(9), exit: wall(10), rating: 3)],
      );

      expect(find.text('Up for 47min'), findsOneWidget);
    });

    testWidgets('the time since surfacing counts a dive logged by hand, '
        'which has a runtime and no exit time', (tester) async {
      await pumpDiveDay(
        tester,
        recording: true,
        now: wall(11, 47),
        dives: [
          dayDive('a', entry: wall(9), exit: wall(10), rating: 3),
          dayDive(
            'b',
            entry: wall(10, 30),
            isDraft: false,
          ).copyWith(runtime: const Duration(minutes: 60)),
        ],
      );

      expect(find.text('Up for 17min'), findsOneWidget);
    });

    testWidgets('no current diver disables Entered water and says why', (
      tester,
    ) async {
      final day = await pumpDiveDay(tester, recording: true, diverId: null);

      expect(find.text('Choose a diver to mark dives.'), findsOneWidget);
      await tester.tap(_button('Entered water'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(day.marks.calls, isEmpty);
    });

    testWidgets('End dive day stops the recorder and returns to Ready', (
      tester,
    ) async {
      final day = await pumpDiveDay(tester, recording: true);

      await tester.tap(_button('End dive day'));
      await tester.pumpAndSettle();

      expect(day.recorder.log, ['stop']);
      expect(_button('Start dive day'), findsOneWidget);
    });

    testWidgets('a recording that cannot stop says so and stays', (
      tester,
    ) async {
      final day = await pumpDiveDay(tester, recording: true);
      day.recorder.failStop = true;

      await tester.tap(_button('End dive day'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
      expect(day.recorder.log, isEmpty);
      expect(_button('End dive day'), findsOneWidget);
    });

    testWidgets('the trailing button of a row opens the dive page', (
      tester,
    ) async {
      await pumpDiveDay(
        tester,
        recording: true,
        dives: [dayDive('a', entry: wall(9), exit: wall(10), rating: 3)],
      );

      await tester.tap(find.byTooltip('Open dive'));
      await tester.pumpAndSettle();
      expect(find.text('dive page a'), findsOneWidget);
    });
  });

  group('a double tap across a step change', () {
    testWidgets('a second tap straight after Entered water does not surface '
        'the dive, though Surfaced is drawn in the same place', (tester) async {
      final day = await pumpDiveDay(tester, recording: true);
      final where = tester.getCenter(_button('Entered water'));

      await tester.tapAt(where);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_button('Surfaced'), findsOneWidget);
      // The wet finger's second registration, 200 ms after the first.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(where);
      await tester.pump();
      expect(day.marks.calls, ['entered:a']);

      // A deliberate tap, once the page has settled, surfaces as usual.
      await tester.pump(kDiveDayTapGuard);
      await tester.tapAt(where);
      await tester.pumpAndSettle();
      expect(day.marks.calls, ['entered:a', 'surfaced']);
    });
  });

  group('In the water', () {
    testWidgets('an open draft: Surfaced, the elapsed time and the entry '
        'time', (tester) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        now: wall(10, 42, 18),
        open: dayDive('open', entry: wall(10)),
      );

      expect(_button('Surfaced'), findsOneWidget);
      expect(find.text('42:18'), findsOneWidget);
      expect(find.textContaining('In since'), findsOneWidget);
      expect(find.text('Entered water'), findsNothing);
      expect(find.text('End dive day'), findsNothing);

      day.clock.add(wall(11, 2, 3));
      await tester.pump();
      await tester.pump();
      expect(find.text('1:02:03'), findsOneWidget);
    });

    testWidgets('a draft opened yesterday still shows Surfaced, with nothing '
        'recording', (tester) async {
      await pumpDiveDay(
        tester,
        now: wall(0, 30),
        open: dayDive('open', entry: wall(23, 40, 0, 21)),
      );

      expect(_button('Surfaced'), findsOneWidget);
      expect(find.text('50:00'), findsOneWidget);
    });

    testWidgets('Surfaced closes the dive and opens its debrief', (
      tester,
    ) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        open: dayDive('open', entry: wall(14)),
      );

      await tester.tap(_button('Surfaced'));
      await tester.pumpAndSettle();

      expect(day.marks.calls, ['surfaced']);
      expect(day.container.read(openDebriefProvider), 'open');
      expect(day.container.read(offeredDebriefsProvider), {'open'});
      expect(find.text('Surfaced'), findsNothing);
    });

    testWidgets('a Surfaced that throws shows a message and stays', (
      tester,
    ) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        open: dayDive('open', entry: wall(14)),
      );
      day.marks.fail = true;

      await tester.tap(_button('Surfaced'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('That could not be saved. Try again.'), findsOneWidget);
      expect(_button('Surfaced'), findsOneWidget);
      expect(day.container.read(openDebriefProvider), isNull);
    });
  });

  group('the debrief opening by itself', () {
    testWidgets('opening the page with an owed dive opens its debrief, '
        'once', (tester) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        dives: [dayDive('owed', entry: wall(9), exit: wall(10))],
      );

      expect(day.container.read(openDebriefProvider), 'owed');
      expect(day.container.read(offeredDebriefsProvider), {'owed'});

      day.container.read(openDebriefProvider.notifier).close();
      await tester.pumpAndSettle();
      day.refreshDives();
      await tester.pumpAndSettle();

      expect(day.container.read(openDebriefProvider), isNull);
      expect(_button('Entered water'), findsOneWidget);
    });

    testWidgets('a dive surfaced from the lock screen is offered when it '
        'reaches the list', (tester) async {
      final day = await pumpDiveDay(tester, recording: true);
      expect(day.container.read(openDebriefProvider), isNull);

      day.dives.value = [dayDive('lock', entry: wall(13), exit: wall(14))];
      day.refreshDives();
      await tester.pumpAndSettle();

      expect(day.container.read(openDebriefProvider), 'lock');
    });

    testWidgets('a lock screen Surfaced offers the dive just made, not the '
        'one before it, while the day is still being re-read', (tester) async {
      final one = dayDive('one', entry: wall(9), exit: wall(10));
      // The page first opens in the water, so the first dive of the day was
      // never offered.
      final day = await pumpDiveDay(
        tester,
        recording: true,
        open: dayDive('two', entry: wall(13)),
        dives: [one],
      );
      expect(day.container.read(openDebriefProvider), isNull);

      // The mark ticks both: the open draft settles first, while the day
      // still shows what it held before the mark.
      final reading = Completer<void>();
      day.divesHold.value = reading;
      day.dives.value = [one, dayDive('two', entry: wall(13), exit: wall(14))];
      day.open.value = null;
      day.refreshDives();
      day.container.invalidate(markingDraftProvider);
      await tester.pumpAndSettle();
      expect(day.container.read(openDebriefProvider), isNull);

      reading.complete();
      await tester.pumpAndSettle();
      expect(day.container.read(openDebriefProvider), 'two');
    });

    testWidgets('a Surfaced from the recording strip offers the dive just '
        'made, not the one before it, while the day still shows it in the '
        'water', (tester) async {
      final one = dayDive('one', entry: wall(9), exit: wall(10));
      final two = dayDive('two', entry: wall(13));
      // The page first opens in the water, so the first dive of the day was
      // never offered.
      final day = await pumpDiveDay(
        tester,
        recording: true,
        open: two,
        dives: [one, two],
      );
      expect(day.container.read(openDebriefProvider), isNull);

      // The strip's button re-reads the open draft at once. The day waits
      // for the dives table's next tick, and still holds the dive as open.
      day.open.value = null;
      day.container.invalidate(markingDraftProvider);
      await tester.pumpAndSettle();
      expect(day.container.read(openDebriefProvider), isNull);

      day.dives.value = [one, two.copyWith(exitTime: wall(14))];
      day.refreshDives();
      await tester.pumpAndSettle();
      expect(day.container.read(openDebriefProvider), 'two');
    });

    testWidgets('a logged dive, or one with an answer, is not opened', (
      tester,
    ) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        dives: [
          dayDive('a', entry: wall(9), exit: wall(10)),
          dayDive('b', entry: wall(11), exit: wall(12), isDraft: false),
        ],
      );

      expect(day.container.read(openDebriefProvider), isNull);
    });

    testWidgets('nothing opens while a dive is in the water', (tester) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        open: dayDive('open', entry: wall(14)),
        dives: [dayDive('owed', entry: wall(9), exit: wall(10))],
      );

      expect(day.container.read(openDebriefProvider), isNull);
      expect(_button('Surfaced'), findsOneWidget);
    });

    testWidgets('a tap on a dive in the list opens its debrief', (
      tester,
    ) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        dives: [dayDive('a', entry: wall(9), exit: wall(10), rating: 3)],
      );
      expect(day.container.read(openDebriefProvider), isNull);

      await tester.tap(find.text('Dive 1'));
      await tester.pumpAndSettle();

      expect(day.container.read(openDebriefProvider), 'a');
    });

    testWidgets('a dive entered while a debrief is showing closes the '
        'debrief', (tester) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        dives: [dayDive('owed', entry: wall(9), exit: wall(10))],
      );
      expect(day.container.read(openDebriefProvider), 'owed');

      // As a tap on the lock screen would.
      day.open.value = dayDive('next', entry: wall(14, 30));
      day.container.invalidate(markingDraftProvider);
      await tester.pumpAndSettle();

      expect(_button('Surfaced'), findsOneWidget);
      expect(day.container.read(openDebriefProvider), isNull);
    });
  });

  group('Debrief', () {
    testWidgets('Surfaced shows the first question, an answer is saved, and '
        'Close returns to Between dives', (tester) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        open: dayDive('open', entry: wall(14)),
      );

      await tester.tap(_button('Surfaced'));
      await settleStep(tester);
      expect(find.text('How was the visibility?'), findsOneWidget);
      expect(find.text('Entered water'), findsNothing);

      await tester.tap(find.text('Good'));
      await tester.pumpAndSettle();
      expect(day.debriefStore.saved['open']!.visibilityMinMeters, 15);
      expect(find.text('How strong was the current?'), findsOneWidget);

      await tester.tap(find.byTooltip('Close debrief'));
      await tester.pumpAndSettle();
      expect(day.container.read(openDebriefProvider), isNull);
      expect(_button('Entered water'), findsOneWidget);
    });

    testWidgets('the back button leaves the debrief, not the page', (
      tester,
    ) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        dives: [dayDive('owed', entry: wall(9), exit: wall(10))],
      );
      expect(find.text('How was the visibility?'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(day.container.read(openDebriefProvider), isNull);
      expect(find.text('Dive day'), findsOneWidget);
      expect(_button('Entered water'), findsOneWidget);
    });

    testWidgets('a debrief left open when the page is left is not there on '
        'coming back', (tester) async {
      final day = await pumpDiveDay(
        tester,
        recording: true,
        dives: [dayDive('owed', entry: wall(9), exit: wall(10))],
      );
      expect(find.text('How was the visibility?'), findsOneWidget);

      // As a tap on the navigation bar or the recording strip: the page is
      // replaced, not covered.
      day.router.go('/dives/owed');
      await tester.pumpAndSettle();
      expect(find.text('dive page owed'), findsOneWidget);

      day.router.go('/');
      await tester.pumpAndSettle();

      expect(find.text('How was the visibility?'), findsNothing);
      expect(_button('Entered water'), findsOneWidget);
    });

    testWidgets('each dive gets its own debrief, from the first question', (
      tester,
    ) async {
      await pumpDiveDay(
        tester,
        recording: true,
        dives: [
          dayDive('a', entry: wall(9), exit: wall(10), rating: 3),
          dayDive('b', entry: wall(11), exit: wall(12), rating: 4),
        ],
      );

      await tester.tap(find.text('Dive 1'));
      await settleStep(tester);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 5'), findsOneWidget);
      await tester.tap(find.byTooltip('Close debrief'));
      await settleStep(tester);

      await tester.tap(find.text('Dive 2'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 5'), findsOneWidget);
    });
  });

  group('layout', () {
    for (final (name, size, scale) in [
      ('a small phone', const Size(320, 568), 1.0),
      ('a phone on its side', const Size(844, 390), 1.0),
      ('a tablet', const Size(1024, 768), 1.0),
      ('a phone at text scale 2', const Size(390, 844), 2.0),
      ('a small phone at text scale 2', const Size(320, 568), 2.0),
    ]) {
      testWidgets('no overflow on $name, in every plain step', (tester) async {
        final dives = [
          for (var i = 0; i < 8; i++)
            dayDive(
              'd$i',
              entry: wall(6 + i),
              exit: wall(6 + i, 45),
              rating: 3,
            ),
        ];
        // Ready, with the summary and the notice.
        await pumpDiveDay(
          tester,
          size: size,
          textScale: scale,
          dives: dives,
          geolocator: FakeDayGeolocator(serviceOn: false),
        );
        await tester.tap(_button('Start dive day'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await pumpDiveDay(
          tester,
          size: size,
          textScale: scale,
          recording: true,
          dives: dives,
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(_button('Entered water')).height,
          greaterThanOrEqualTo(kDiveDayPrimaryMinHeight),
        );

        await tester.pumpWidget(const SizedBox());
        await pumpDiveDay(
          tester,
          size: size,
          textScale: scale,
          recording: true,
          open: dayDive('open', entry: wall(14)),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the big button is in the same place in every plain step, '
        'with or without dives', (tester) async {
      await pumpDiveDay(tester);
      final ready = tester.getTopLeft(_button('Start dive day'));
      // Under the app bar and the status line, not centred on the page.
      expect(ready.dy, lessThan(200));

      await tester.pumpWidget(const SizedBox());
      await pumpDiveDay(tester, recording: true);
      expect(tester.getTopLeft(_button('Entered water')), ready);

      await tester.pumpWidget(const SizedBox());
      await pumpDiveDay(
        tester,
        recording: true,
        dives: [dayDive('a', entry: wall(9), exit: wall(10), rating: 3)],
      );
      expect(tester.getTopLeft(_button('Entered water')), ready);

      await tester.pumpWidget(const SizedBox());
      await pumpDiveDay(
        tester,
        recording: true,
        open: dayDive('open', entry: wall(14)),
      );
      expect(tester.getTopLeft(_button('Surfaced')), ready);
      // The running time is under the button, not above it.
      expect(
        tester.getTopLeft(find.text('30:00')).dy,
        greaterThan(tester.getBottomLeft(_button('Surfaced')).dy),
      );
    });

    testWidgets('on a tall phone the primary button stays put while the '
        'list scrolls', (tester) async {
      await pumpDiveDay(
        tester,
        recording: true,
        dives: [
          for (var i = 0; i < 8; i++)
            dayDive(
              'd$i',
              entry: wall(6 + i),
              exit: wall(6 + i, 45),
              rating: 3,
            ),
        ],
      );
      final before = tester.getTopLeft(_button('Entered water'));

      await tester.scrollUntilVisible(
        find.text('Dive 8'),
        200,
        scrollable: find.byType(Scrollable).last,
      );

      expect(tester.getTopLeft(_button('Entered water')), before);
    });

    testWidgets('on a tablet the content keeps a maximum width', (
      tester,
    ) async {
      await pumpDiveDay(tester, recording: true, size: const Size(1024, 768));

      expect(
        tester.getSize(_button('Entered water')).width,
        lessThanOrEqualTo(560),
      );
    });
  });
}
