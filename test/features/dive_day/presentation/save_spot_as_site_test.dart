import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:submersion/features/dive_day/presentation/save_spot_as_site.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/gps_log/data/services/gps_track_recorder.dart';

import '../dive_day_test_support.dart';

Finder _button(String label) => find.widgetWithText(DiveDayActionButton, label);

/// A device that gets no live fix but remembers where it last was.
class _OnlyLastKnown extends FakeDayGeolocator {
  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => Position(
    latitude: 24.55,
    longitude: -81.8,
    timestamp: DateTime.utc(2026, 12, 22, 7),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

/// Save this spot as a site, from the Dive day page (#6052).
void main() {
  group('the one-shot fix', () {
    final defaultGeolocator = GeolocatorPlatform.instance;
    tearDown(() => GeolocatorPlatform.instance = defaultGeolocator);

    test('is never the last known position: the harbour, hours ago', () {
      fakeAsync((async) {
        GeolocatorPlatform.instance = _OnlyLastKnown();
        final container = ProviderContainer();
        var done = false;
        GeoPoint? fix;
        container.read(diveDayOneShotFixProvider)().then((value) {
          fix = value;
          done = true;
        });

        // Past the longest a single attempt may wait for a fix.
        async.elapse(const Duration(seconds: 30));

        expect(done, isTrue);
        expect(fix, isNull);
        container.dispose();
      });
    });
  });

  group('the one-shot fix, with a live position', () {
    final defaultGeolocator = GeolocatorPlatform.instance;
    tearDown(() => GeolocatorPlatform.instance = defaultGeolocator);

    Position live({double accuracy = 5}) => Position(
      latitude: 24.95,
      longitude: -80.45,
      timestamp: DateTime.utc(2026, 12, 22, 14, 30),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

    test('is that position', () async {
      GeolocatorPlatform.instance = FakeDayGeolocator(position: live());
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final fix = await container.read(diveDayOneShotFixProvider)();

      expect(fix, const GeoPoint(24.95, -80.45));
    });

    test('is null when the fix is too coarse for the recorder to keep: the '
        'site would be saved well off the spot', () async {
      GeolocatorPlatform.instance = FakeDayGeolocator(
        position: live(accuracy: GpsTrackRecorder.maxAccuracyMeters + 1),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(await container.read(diveDayOneShotFixProvider)(), isNull);
    });

    test('is null with location off or permission denied, without asking '
        'for a fix', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      GeolocatorPlatform.instance = FakeDayGeolocator(
        serviceOn: false,
        position: live(),
      );
      expect(await container.read(diveDayOneShotFixProvider)(), isNull);

      GeolocatorPlatform.instance = FakeDayGeolocator(
        permission: LocationPermission.deniedForever,
        position: live(),
      );
      expect(await container.read(diveDayOneShotFixProvider)(), isNull);
    });
  });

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

    testWidgets('a fix that arrives after the diver has gone in opens '
        'nothing over the page', (tester) async {
      final fix = Completer<GeoPoint?>();
      await pumpDiveDay(
        tester,
        recording: true,
        extraOverrides: [
          diveDayOneShotFixProvider.overrideWithValue(() => fix.future),
        ],
      );

      await tester.tap(_button('Save this spot as a site'));
      await tester.pump();
      await tester.tap(_button('Entered water'));
      await tester.pumpAndSettle();
      expect(_button('Surfaced'), findsOneWidget);

      fix.complete(const GeoPoint(24.95, -80.45));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('new site page'), findsNothing);
      expect(_button('Surfaced'), findsOneWidget);
    });

    testWidgets('a fix that arrives after the diver has opened a dive opens '
        'nothing over that page, and says nothing over it', (tester) async {
      for (final arriving in [const GeoPoint(24.95, -80.45), null]) {
        final fix = Completer<GeoPoint?>();
        await pumpDiveDay(
          tester,
          recording: true,
          dives: [dayDive('a', entry: wall(9), exit: wall(10), rating: 3)],
          extraOverrides: [
            diveDayOneShotFixProvider.overrideWithValue(() => fix.future),
          ],
        );

        await tester.tap(_button('Save this spot as a site'));
        await tester.pump();
        await tester.tap(find.byTooltip('Open dive'));
        await tester.pumpAndSettle();
        expect(find.text('dive page a'), findsOneWidget);

        fix.complete(arriving);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('new site page'), findsNothing);
        expect(find.textContaining('No position yet'), findsNothing);
        expect(find.text('dive page a'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('ending the day while a fix is still awaited leaves Start '
        'dive day usable, though it is drawn where Save this spot was', (
      tester,
    ) async {
      final fix = Completer<GeoPoint?>();
      final day = await pumpDiveDay(
        tester,
        recording: true,
        extraOverrides: [
          diveDayOneShotFixProvider.overrideWithValue(() => fix.future),
        ],
      );

      await tester.tap(_button('Save this spot as a site'));
      await tester.pump();
      await tester.tap(_button('End dive day'));
      await settleStep(tester);
      expect(day.recorder.log, ['stop']);

      await tester.tap(_button('Start dive day'));
      await tester.pumpAndSettle();
      expect(day.recorder.log, ['stop', 'start']);

      fix.complete(null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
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
