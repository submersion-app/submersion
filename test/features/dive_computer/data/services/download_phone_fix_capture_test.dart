import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/data/services/download_phone_fix_capture.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';

PhoneFix _fix(double accuracy, {double lat = 46.5}) => PhoneFix(
  point: GeoPoint(lat, 7.5),
  accuracyMeters: accuracy,
  takenAtWallClock: DateTime.utc(2026, 7, 1, 15),
);

void main() {
  test('keeps the most accurate fix while the receiver settles', () async {
    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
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
      openStream: () async => controller.stream,
    );

    await capture.start();
    controller.add(_fix(double.nan));
    await Future<void>.delayed(Duration.zero);

    expect(capture.bestFix, isNull);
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
      openStream: () async => throw StateError('no plugin'),
    );
    await failing.start();
    expect(failing.bestFix, isNull);

    final controller = StreamController<PhoneFix>();
    final capture = DownloadPhoneFixCapture(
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
}
