import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'package:submersion/features/dive_computer/data/services/download_phone_fix_capture.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';

class _FakeGeolocator extends GeolocatorPlatform
    with MockPlatformInterfaceMixin {
  _FakeGeolocator({
    this.serviceEnabled = true,
    this.permission = LocationPermission.denied,
    this.requestResult = LocationPermission.whileInUse,
  });

  bool serviceEnabled;
  LocationPermission permission;
  final LocationPermission requestResult;
  int requests = 0;

  /// What [requestPermission] waits for, when set: an answer that is late,
  /// or never comes.
  Completer<LocationPermission>? answer;

  /// The running stream, when set; otherwise one fix, then done.
  Stream<Position>? positions;

  /// The settings of each stream asked for, and of each one-time request.
  final streamSettings = <LocationSettings?>[];
  final currentSettings = <LocationSettings?>[];

  /// Google's Location Accuracy is off and the diver declines the dialog
  /// that asks for it: Play Services then gives no position, though the
  /// receiver does.
  bool declinesAccuracyDialog = false;
  int accuracyDialogs = 0;

  /// What a one-time request gives, when set; otherwise it fails.
  Position? current;
  int currentRequests = 0;

  /// Whether a request with [settings] meets the dialog, and so fails.
  bool _meetsDialog(LocationSettings? settings) {
    final receiverOnly =
        settings is AndroidSettings && settings.forceLocationManager;
    if (!declinesAccuracyDialog || receiverOnly) return false;
    accuracyDialogs++;
    return true;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    final late = answer;
    if (late != null) return late.future;
    permission = requestResult;
    return requestResult;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    streamSettings.add(locationSettings);
    final running = positions;
    if (running != null) return running;
    return _meetsDialog(locationSettings)
        ? Stream.error(const LocationServiceDisabledException())
        : Stream.value(_position(12));
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    currentRequests++;
    currentSettings.add(locationSettings);
    if (_meetsDialog(locationSettings)) {
      throw const LocationServiceDisabledException();
    }
    final position = current;
    if (position == null) throw TimeoutException('no fix');
    return position;
  }
}

Position _position(double accuracy) => Position(
  latitude: 46.5,
  longitude: 7.5,
  timestamp: DateTime.utc(2026, 7, 1, 13),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// The phone's clock while the capture runs.
final _now = DateTime.utc(2026, 7, 1, 15);

PhoneFix _fix(double accuracy, {double lat = 46.5, DateTime? takenAt}) =>
    PhoneFix(
      point: GeoPoint(lat, 7.5),
      accuracyMeters: accuracy,
      takenAtWallClock: takenAt ?? _now,
    );

void main() {
  test('keeps the most accurate fix while the receiver settles', () async {
    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
      wallClockNow: () => _now,
      openStream: () async => controller.stream,
    );

    await capture.start();
    controller.add(_fix(80, lat: 1));
    controller.add(_fix(25, lat: 2));
    controller.add(_fix(60, lat: 3));
    await Future<void>.delayed(Duration.zero);

    expect(capture.bestFix?.accuracyMeters, 25);
    expect(capture.bestFix?.point.latitude, 2);
    await capture.stop();
    await controller.close();
  });

  test('stops listening once a fix is good enough', () async {
    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
      wallClockNow: () => _now,
      openStream: () async => controller.stream,
      goodEnoughMeters: 10,
    );

    await capture.start();
    controller.add(_fix(8));
    await Future<void>.delayed(Duration.zero);

    expect(controller.hasListener, isFalse);
    expect(capture.bestFix?.accuracyMeters, 8);
    await controller.close();
  });

  test('ignores a fix with no usable accuracy', () async {
    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
      wallClockNow: () => _now,
      openStream: () async => controller.stream,
    );

    await capture.start();
    controller.add(_fix(double.nan));
    await Future<void>.delayed(Duration.zero);

    expect(capture.bestFix, isNull);
    await capture.stop();
    await controller.close();
  });

  test('does not take an unknown accuracy (0.0) for a perfect fix', () async {
    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
      wallClockNow: () => _now,
      openStream: () async => controller.stream,
    );

    await capture.start();
    controller.add(_fix(0, lat: 1));
    controller.add(_fix(15, lat: 2));
    controller.add(_fix(0, lat: 3));
    await Future<void>.delayed(Duration.zero);

    expect(capture.bestFix?.point.latitude, 2);
    expect(controller.hasListener, isTrue);
    await capture.stop();
    await controller.close();
  });

  test('passes over the cached position a stream starts with', () async {
    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
      wallClockNow: () => _now,
      openStream: () async => controller.stream,
    );

    await capture.start();
    // Accurate enough to end the capture, were it not from the car park.
    controller.add(
      _fix(5, lat: 1, takenAt: _now.subtract(const Duration(minutes: 70))),
    );
    controller.add(
      _fix(5, lat: 2, takenAt: _now.subtract(const Duration(seconds: 31))),
    );
    await Future<void>.delayed(Duration.zero);
    expect(capture.bestFix, isNull);
    expect(controller.hasListener, isTrue);

    controller.add(
      _fix(20, lat: 3, takenAt: _now.subtract(const Duration(seconds: 2))),
    );
    await Future<void>.delayed(Duration.zero);

    expect(capture.bestFix?.point.latitude, 3);
    await capture.stop();
    await controller.close();
  });

  test('gives no fix when location is off or refused', () async {
    final capture = DownloadPhoneFixCapture(openStream: () async => null);
    await capture.start();
    expect(capture.bestFix, isNull);
  });

  test('survives a stream that cannot be opened or fails', () async {
    final failing = DownloadPhoneFixCapture(
      wallClockNow: () => _now,
      openStream: () async => throw StateError('no plugin'),
    );
    await failing.start();
    expect(failing.bestFix, isNull);

    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
      wallClockNow: () => _now,
      openStream: () async => controller.stream,
    );
    await capture.start();
    controller.add(_fix(30));
    controller.addError(StateError('receiver lost'));
    await Future<void>.delayed(Duration.zero);

    expect(capture.bestFix?.accuracyMeters, 30);
    expect(controller.hasListener, isFalse);
    await controller.close();
  });

  test('does not listen when stopped before the stream opened', () async {
    final opened = Completer<Stream<PhoneFix>?>();
    // Broadcast: closing a single-subscription controller nobody listened
    // to never completes.
    final controller = StreamController<PhoneFix>.broadcast();
    final capture = DownloadPhoneFixCapture(openStream: () => opened.future);

    final starting = capture.start();
    await capture.stop();
    opened.complete(controller.stream);
    await starting;

    expect(controller.hasListener, isFalse);
    await controller.close();
  });

  test('stops after its time limit', () {
    fakeAsync((async) {
      final controller = StreamController<PhoneFix>();
      final capture = DownloadPhoneFixCapture(
        wallClockNow: () => _now,
        openStream: () async => controller.stream,
        maxDuration: const Duration(minutes: 10),
      );
      capture.start();
      async.flushMicrotasks();
      expect(controller.hasListener, isTrue);

      async.elapse(const Duration(minutes: 10));
      async.flushMicrotasks();

      expect(controller.hasListener, isFalse);
      controller.close();
    });
  });

  // From here on the phone may leave the site: a sharper fix from the car
  // park must not replace the one from the water's edge.
  group('once the download has ended', () {
    late StreamController<PhoneFix> controller;
    late DownloadPhoneFixCapture capture;

    setUp(() async {
      controller = StreamController<PhoneFix>();
      capture = DownloadPhoneFixCapture(
        wallClockNow: () => _now,
        openStream: () async => controller.stream,
      );
      await capture.start();
    });

    tearDown(() async {
      await capture.stop();
      await controller.close();
    });

    test('keeps a usable fix and stops listening', () async {
      controller.add(_fix(14, lat: 1));
      await Future<void>.delayed(Duration.zero);

      capture.settleFor(100);
      expect(controller.hasListener, isFalse);
      controller.add(_fix(9, lat: 2));
      await Future<void>.delayed(Duration.zero);

      expect(capture.bestFix?.point.latitude, 1);
    });

    test('takes the first usable fix when it holds none', () async {
      controller.add(_fix(400, lat: 1));
      await Future<void>.delayed(Duration.zero);

      capture.settleFor(100);
      expect(controller.hasListener, isTrue);
      controller.add(_fix(250, lat: 2));
      controller.add(_fix(60, lat: 3));
      controller.add(_fix(12, lat: 4));
      await Future<void>.delayed(Duration.zero);

      expect(capture.bestFix?.point.latitude, 3);
      expect(controller.hasListener, isFalse);
    });
  });

  // The diver may have moved between the two downloads.
  group('started again for another download', () {
    test('forgets the earlier position and looks for a new one', () async {
      final controller = StreamController<PhoneFix>.broadcast();
      var opened = 0;
      final capture = DownloadPhoneFixCapture(
        wallClockNow: () => _now,
        openStream: () async {
          opened++;
          return controller.stream;
        },
      );
      await capture.start();
      controller.add(_fix(8, lat: 1));
      await Future<void>.delayed(Duration.zero);
      expect(controller.hasListener, isFalse);

      await capture.start();
      expect(capture.bestFix, isNull);
      controller.add(_fix(40, lat: 2));
      await Future<void>.delayed(Duration.zero);

      expect(opened, 2);
      expect(capture.bestFix?.point.latitude, 2);
      await capture.stop();
      expect(controller.hasListener, isFalse);
      await controller.close();
    });

    test('opens a stream anew while the first still runs', () async {
      // One beside a recorded track gives the phone's position only as it
      // opens, so the running one may have nothing more to say.
      final first = StreamController<PhoneFix>();
      final second = StreamController<PhoneFix>();
      final streams = [first.stream, second.stream];
      final capture = DownloadPhoneFixCapture(
        wallClockNow: () => _now,
        openStream: () async => streams.removeAt(0),
      );
      await capture.start();
      first.add(_fix(30, lat: 1));
      await Future<void>.delayed(Duration.zero);
      capture.settleFor(20);

      await capture.start();
      expect(first.hasListener, isFalse);
      second.add(_fix(15, lat: 2));
      second.add(_fix(12, lat: 3));
      await Future<void>.delayed(Duration.zero);

      // The end of the first download no longer settles it either.
      expect(capture.bestFix?.point.latitude, 3);
      expect(second.hasListener, isTrue);
      await capture.stop();
      await first.close();
      await second.close();
    });

    test('waits for a stream still being opened', () async {
      // The permission prompt is up: a second request would be dropped.
      final opening = Completer<Stream<PhoneFix>?>();
      final controller = StreamController<PhoneFix>();
      var opened = 0;
      final capture = DownloadPhoneFixCapture(
        wallClockNow: () => _now,
        openStream: () {
          opened++;
          return opening.future;
        },
      );
      final starting = capture.start();
      await capture.stop();
      await capture.start();
      opening.complete(controller.stream);
      await starting;

      expect(opened, 1);
      expect(controller.hasListener, isTrue);
      await capture.stop();
      await controller.close();
    });
  });

  group('geolocatorPhoneFixes', () {
    final defaultGeolocator = GeolocatorPlatform.instance;
    tearDown(() => GeolocatorPlatform.instance = defaultGeolocator);

    test('asks for the permission when allowed to', () async {
      final fake = _FakeGeolocator();
      GeolocatorPlatform.instance = fake;
      var declined = 0;

      final stream = await geolocatorPhoneFixes(
        mayAsk: true,
        onDeclined: () => declined++,
      );

      expect(fake.requests, 1);
      // Granted, perhaps for this once only: the next download may ask.
      expect(declined, 0);
      final fix = await stream!.first;
      expect(fix.accuracyMeters, 12);
      expect(fix.point.latitude, 46.5);
    });

    test('counts as declined only once the diver said no', () async {
      final fake = _FakeGeolocator()..answer = Completer<LocationPermission>();
      GeolocatorPlatform.instance = fake;
      var declined = 0;

      final opening = geolocatorPhoneFixes(
        mayAsk: true,
        onDeclined: () => declined++,
      );
      await Future<void>.delayed(Duration.zero);
      // Android drops a request made while another prompt is up, without an
      // answer: the next download has to ask again.
      expect(fake.requests, 1);
      expect(declined, 0);

      fake.answer!.complete(LocationPermission.denied);
      expect(await opening, isNull);
      expect(declined, 1);
    });

    test('asks for the position itself while a track is recording', () async {
      // The one stream of the app is the recorder's: it reports only when
      // the phone moves, and never repeats its last position.
      final recorder = StreamController<Position>.broadcast();
      final fake = _FakeGeolocator(permission: LocationPermission.whileInUse)
        ..positions = recorder.stream
        ..current = _position(9);
      GeolocatorPlatform.instance = fake;

      final stream = await geolocatorPhoneFixes(isRecording: () => true);
      final seen = <double>[];
      final subscription = stream!.listen((f) => seen.add(f.accuracyMeters));
      await Future<void>.delayed(Duration.zero);
      expect(seen, [9]);

      recorder.add(_position(7));
      await Future<void>.delayed(Duration.zero);
      expect(seen, [9, 7]);

      await subscription.cancel();
      expect(recorder.hasListener, isFalse);
      await recorder.close();
    });

    test('goes on with the stream when the position request fails', () async {
      final recorder = StreamController<Position>.broadcast();
      GeolocatorPlatform.instance = _FakeGeolocator(
        permission: LocationPermission.whileInUse,
      )..positions = recorder.stream;

      final stream = await geolocatorPhoneFixes(isRecording: () => true);
      final seen = <double>[];
      final subscription = stream!.listen((f) => seen.add(f.accuracyMeters));
      await Future<void>.delayed(Duration.zero);
      recorder.add(_position(7));
      await Future<void>.delayed(Duration.zero);

      expect(seen, [7]);
      await subscription.cancel();
      await recorder.close();
    });

    test('asks for no position of its own with no recording', () async {
      final fake = _FakeGeolocator(permission: LocationPermission.whileInUse)
        ..current = _position(9);
      GeolocatorPlatform.instance = fake;

      final stream = await geolocatorPhoneFixes(isRecording: () => false);

      expect((await stream!.toList()).map((f) => f.accuracyMeters), [12]);
      expect(fake.currentRequests, 0);
    });

    // The plugin keeps a stream it was asked for until a listener cancels
    // it: one nobody listens to would reach the next surface track with the
    // download's settings, which stop once the phone is locked.
    test('asks the plugin for no stream before one is listened to', () async {
      final fake = _FakeGeolocator(permission: LocationPermission.whileInUse);
      GeolocatorPlatform.instance = fake;

      final stream = await geolocatorPhoneFixes();
      expect(fake.streamSettings, isEmpty);

      await stream!.first;
      expect(fake.streamSettings, hasLength(1));
    });

    test('leaves no stream behind when the wizard closes at the permission '
        'prompt', () async {
      final fake = _FakeGeolocator()..answer = Completer<LocationPermission>();
      GeolocatorPlatform.instance = fake;
      final capture = DownloadPhoneFixCapture(
        openStream: () => geolocatorPhoneFixes(mayAsk: true),
      );

      final starting = capture.start();
      await Future<void>.delayed(Duration.zero);
      await capture.stop();
      fake.answer!.complete(LocationPermission.whileInUse);
      await starting;

      expect(fake.streamSettings, isEmpty);
    });

    group("with Google's Location Accuracy off", () {
      late _FakeGeolocator fake;
      late int declined;

      setUp(() {
        fake = _FakeGeolocator(permission: LocationPermission.whileInUse)
          ..declinesAccuracyDialog = true;
        GeolocatorPlatform.instance = fake;
        declined = 0;
      });
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      test('reads the receiver once the dialog was declined', () async {
        final stream = await geolocatorPhoneFixes(
          onAccuracyDeclined: () => declined++,
        );

        expect((await stream!.toList()).map((f) => f.accuracyMeters), [12]);
        expect(fake.accuracyDialogs, 1);
        expect(declined, 1);
      });

      test('shows no dialog after that', () async {
        final stream = await geolocatorPhoneFixes(
          receiverOnly: true,
          onAccuracyDeclined: () => declined++,
        );

        expect((await stream!.toList()).map((f) => f.accuracyMeters), [12]);
        expect(fake.accuracyDialogs, 0);
        expect(declined, 0);
      });

      test('reads the receiver beside a recording too', () async {
        final recorder = StreamController<Position>.broadcast();
        fake
          ..positions = recorder.stream
          ..current = _position(9);

        final stream = await geolocatorPhoneFixes(
          isRecording: () => true,
          onAccuracyDeclined: () => declined++,
        );
        expect((await stream!.first).accuracyMeters, 9);
        expect(fake.accuracyDialogs, 1);
        expect(declined, 1);

        final next = await geolocatorPhoneFixes(
          isRecording: () => true,
          receiverOnly: true,
        );
        expect((await next!.first).accuracyMeters, 9);
        expect(fake.accuracyDialogs, 1);
        await recorder.close();
      });

      test('does not take location turned off for a declined dialog', () async {
        final stream = await geolocatorPhoneFixes(
          onAccuracyDeclined: () => declined++,
        );
        fake.serviceEnabled = false;

        await expectLater(
          stream!.toList(),
          throwsA(isA<LocationServiceDisabledException>()),
        );
        expect(declined, 0);
        expect(fake.streamSettings, hasLength(1));
      });

      test(
        'fails with the first error where there is no such dialog',
        () async {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          final stream = await geolocatorPhoneFixes(
            receiverOnly: true,
            onAccuracyDeclined: () => declined++,
          );

          await expectLater(
            stream!.toList(),
            throwsA(isA<LocationServiceDisabledException>()),
          );
          expect(declined, 0);
        },
      );
    });

    test('never asks when it may not', () async {
      final fake = _FakeGeolocator();
      GeolocatorPlatform.instance = fake;

      final stream = await geolocatorPhoneFixes();

      expect(fake.requests, 0);
      expect(stream, isNull);
    });

    test('reads positions without asking when already granted', () async {
      final fake = _FakeGeolocator(permission: LocationPermission.whileInUse);
      GeolocatorPlatform.instance = fake;

      final stream = await geolocatorPhoneFixes(mayAsk: true);

      expect(fake.requests, 0);
      expect(stream, isNotNull);
    });

    test('gives nothing when declined or location is off', () async {
      GeolocatorPlatform.instance = _FakeGeolocator(
        requestResult: LocationPermission.denied,
      );
      expect(await geolocatorPhoneFixes(mayAsk: true), isNull);

      GeolocatorPlatform.instance = _FakeGeolocator(serviceEnabled: false);
      expect(await geolocatorPhoneFixes(mayAsk: true), isNull);
    });
  });
}
