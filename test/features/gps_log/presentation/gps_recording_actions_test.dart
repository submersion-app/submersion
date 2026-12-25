import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:submersion/features/gps_log/data/repositories/gps_track_repository.dart';
import 'package:submersion/features/gps_log/data/services/gps_track_recorder.dart';
import 'package:submersion/features/gps_log/presentation/gps_recording_actions.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import 'widgets/dive_mark_buttons_test.dart';

class _Geolocator extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  _Geolocator({
    this.serviceOn = true,
    this.permission = LocationPermission.whileInUse,
    this.afterRequest = LocationPermission.whileInUse,
  });

  final bool serviceOn;
  final LocationPermission permission;
  final LocationPermission afterRequest;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceOn;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async => afterRequest;
}

/// Records start() and stop() without timers or database writes.
class _SpyRecorder extends GpsTrackRecorder {
  _SpyRecorder(this.log) : super(repository: GpsTrackRepository());

  final List<String> log;

  /// Makes start() fail, as a track that cannot be written would.
  bool failStart = false;

  @override
  Future<void> start({
    required String notificationTitle,
    required String notificationText,
  }) async {
    if (failStart) throw StateError('no track');
    log.add('start');
  }

  @override
  Future<void> stop() async => log.add('stop');
}

/// Two buttons that run the flows and keep what they returned.
class _Probe extends ConsumerWidget {
  const _Probe(this.outcomes, {this.thrown});

  final List<GpsStartOutcome> outcomes;

  /// Keeps what "enter" throws, for the test that expects it to throw.
  /// Null leaves a throw unhandled, which fails any other test.
  final List<Object>? thrown;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      TextButton(
        onPressed: () async =>
            outcomes.add(await startGpsRecording(ref, context.l10n)),
        child: const Text('start'),
      ),
      TextButton(
        onPressed: () async {
          final l10n = context.l10n;
          final thrown = this.thrown;
          if (thrown == null) {
            outcomes.add(await enterWaterStartingRecording(ref, l10n, 'a'));
            return;
          }
          try {
            outcomes.add(await enterWaterStartingRecording(ref, l10n, 'a'));
          } catch (e) {
            thrown.add(e);
          }
        },
        child: const Text('enter'),
      ),
    ],
  );
}

/// The recording flows the GPS card and the Dive day page share (#6052).
void main() {
  final defaultGeolocator = GeolocatorPlatform.instance;
  tearDown(() => GeolocatorPlatform.instance = defaultGeolocator);

  Future<
    ({
      List<String> recorder,
      FakeDiveMarks marks,
      List<GpsStartOutcome> outcomes,
      List<Object> thrown,
    })
  >
  pump(
    WidgetTester tester, {
    bool marksFail = false,
    bool startFails = false,
  }) async {
    final log = <String>[];
    final outcomes = <GpsStartOutcome>[];
    final thrown = <Object>[];
    final marks = FakeDiveMarks()..fail = marksFail;
    await pumpMarks(
      tester,
      harness([
        ...await markOverrides(marks),
        gpsTrackRecorderProvider.overrideWithValue(
          _SpyRecorder(log)..failStart = startFails,
        ),
      ], _Probe(outcomes, thrown: startFails ? thrown : null)),
    );
    return (recorder: log, marks: marks, outcomes: outcomes, thrown: thrown);
  }

  testWidgets('start returns locationOff and does not start the recorder', (
    tester,
  ) async {
    GeolocatorPlatform.instance = _Geolocator(serviceOn: false);
    final log = await pump(tester);

    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();

    expect(log.outcomes, [GpsStartOutcome.locationOff]);
    expect(log.recorder, isEmpty);
  });

  testWidgets('start returns permissionDenied when the request is refused', (
    tester,
  ) async {
    GeolocatorPlatform.instance = _Geolocator(
      permission: LocationPermission.denied,
      afterRequest: LocationPermission.denied,
    );
    final log = await pump(tester);

    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();

    expect(log.outcomes, [GpsStartOutcome.permissionDenied]);
    expect(log.recorder, isEmpty);
  });

  testWidgets('start returns permissionDenied when it is denied for good', (
    tester,
  ) async {
    GeolocatorPlatform.instance = _Geolocator(
      permission: LocationPermission.deniedForever,
    );
    final log = await pump(tester);

    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();

    expect(log.outcomes, [GpsStartOutcome.permissionDenied]);
    expect(log.recorder, isEmpty);
  });

  testWidgets('start asks once, then starts the recorder when allowed', (
    tester,
  ) async {
    GeolocatorPlatform.instance = _Geolocator(
      permission: LocationPermission.denied,
    );
    final log = await pump(tester);

    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();

    expect(log.outcomes, [GpsStartOutcome.started]);
    expect(log.recorder, ['start']);
  });

  testWidgets('enter water starts the recording, then marks the diver', (
    tester,
  ) async {
    GeolocatorPlatform.instance = _Geolocator();
    final log = await pump(tester);

    await tester.tap(find.text('enter'));
    await tester.pumpAndSettle();

    expect(log.outcomes, [GpsStartOutcome.started]);
    expect(log.recorder, ['start']);
    expect(log.marks.calls, ['entered:a']);
  });

  testWidgets('enter water marks the diver even when location is off', (
    tester,
  ) async {
    GeolocatorPlatform.instance = _Geolocator(serviceOn: false);
    final log = await pump(tester);

    await tester.tap(find.text('enter'));
    await tester.pumpAndSettle();

    expect(log.outcomes, [GpsStartOutcome.locationOff]);
    expect(log.recorder, isEmpty);
    expect(log.marks.calls, ['entered:a']);
  });

  testWidgets('enter water marks the diver even when the recording cannot '
      'start', (tester) async {
    GeolocatorPlatform.instance = _Geolocator();
    final log = await pump(tester, startFails: true);

    await tester.tap(find.text('enter'));
    await tester.pumpAndSettle();

    // The start's own failure still reaches the caller.
    expect(log.thrown.single, isStateError);
    expect(log.outcomes, isEmpty);
    expect(log.recorder, isEmpty);
    expect(log.marks.calls, ['entered:a']);
  });

  testWidgets('a mark that fails is logged, never left unhandled', (
    tester,
  ) async {
    GeolocatorPlatform.instance = _Geolocator();
    final log = await pump(tester, marksFail: true);

    await tester.tap(find.text('enter'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(log.outcomes, [GpsStartOutcome.started]);
  });
}
