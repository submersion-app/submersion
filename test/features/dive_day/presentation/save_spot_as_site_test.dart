import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_day/presentation/save_spot_as_site.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../dive_day_test_support.dart';

Finder _button(String label) => find.widgetWithText(DiveDayActionButton, label);

/// Save this spot as a site, from the Dive day page (#6052).
void main() {
  group('freshestFix', () {
    final now = DateTime.utc(2026, 12, 22, 14, 30);
    const boat = GeoPoint(24.95, -80.45);
    const oneShot = GeoPoint(25.0, -80.5);

    test('a 10 second old recorder fix is used, and no one-shot is asked '
        'for', () async {
      final recorder = SpyDayRecorder(recording: true)
        ..fix = (position: boat, at: now.subtract(const Duration(seconds: 10)));
      addTearDown(recorder.close);
      var asked = 0;

      final fix = await freshestFix(
        recorder,
        oneShot: () async {
          asked++;
          return oneShot;
        },
        now: () => now,
      );

      expect(fix, boat);
      expect(asked, 0);
    });

    test('a 31 second old recorder fix asks for a one-shot', () async {
      final recorder = SpyDayRecorder(recording: true)
        ..fix = (position: boat, at: now.subtract(const Duration(seconds: 31)));
      addTearDown(recorder.close);

      final fix = await freshestFix(
        recorder,
        oneShot: () async => oneShot,
        now: () => now,
      );

      expect(fix, oneShot);
    });

    test('a stale recorder fix is not used when the one-shot fails: the boat '
        'may have moved', () async {
      final recorder = SpyDayRecorder(recording: true)
        ..fix = (position: boat, at: now.subtract(const Duration(minutes: 4)));
      addTearDown(recorder.close);

      final fix = await freshestFix(
        recorder,
        oneShot: () async => null,
        now: () => now,
      );

      expect(fix, isNull);
    });

    test('no recorder fix and no one-shot gives null', () async {
      final recorder = SpyDayRecorder(recording: true);
      addTearDown(recorder.close);

      final fix = await freshestFix(
        recorder,
        oneShot: () async => null,
        now: () => now,
      );

      expect(fix, isNull);
    });
  });

  group('on the page', () {
    testWidgets('with a fix the new site page opens seeded with it', (
      tester,
    ) async {
      await pumpDiveDay(
        tester,
        recording: true,
        extraOverrides: [
          diveDayOneShotFixProvider.overrideWithValue(
            () async => const GeoPoint(24.95, -80.45),
          ),
        ],
      );

      await tester.tap(_button('Save this spot as a site'));
      await tester.pumpAndSettle();

      expect(find.textContaining('new site page'), findsOneWidget);
      expect(find.textContaining('24.95'), findsOneWidget);
      expect(find.textContaining('-80.45'), findsOneWidget);
    });

    testWidgets('with no fix a message is shown and nothing opens', (
      tester,
    ) async {
      // What location off, or permission denied for good, comes to.
      await pumpDiveDay(
        tester,
        recording: true,
        extraOverrides: [
          diveDayOneShotFixProvider.overrideWithValue(() async => null),
        ],
      );

      await tester.tap(_button('Save this spot as a site'));
      await tester.pumpAndSettle();

      expect(find.textContaining('new site page'), findsNothing);
      expect(find.textContaining('No position yet'), findsOneWidget);
      expect(_button('Save this spot as a site'), findsOneWidget);
    });

    testWidgets('a one-shot that throws is a message, not an error', (
      tester,
    ) async {
      await pumpDiveDay(
        tester,
        recording: true,
        extraOverrides: [
          diveDayOneShotFixProvider.overrideWithValue(
            () async => throw StateError('no location plugin'),
          ),
        ],
      );

      await tester.tap(_button('Save this spot as a site'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('No position yet'), findsOneWidget);
    });

    testWidgets('it is not offered before the day starts or in the water', (
      tester,
    ) async {
      await pumpDiveDay(tester);
      expect(find.text('Save this spot as a site'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await pumpDiveDay(
        tester,
        recording: true,
        open: dayDive('open', entry: wall(14)),
      );
      expect(find.text('Save this spot as a site'), findsNothing);
    });
  });
}
