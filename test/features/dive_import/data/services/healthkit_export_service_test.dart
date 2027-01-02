import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_import/data/services/healthkit_export_service.dart';
import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(HealthKitExportService.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  final payload = WorkoutPayload(
    diveId: 'd1',
    start: DateTime.utc(2024, 6, 1, 14),
    end: DateTime.utc(2024, 6, 1, 14, 40),
    syncVersion: 5,
  );

  void handle(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return handler(call);
    });
  }

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('saves a dive and returns the workout id', () async {
    handle((_) async => {'uuid': 'uuid-1', 'holdsEnergy': false});

    expect(
      await HealthKitExportService(
        isPlatformSupported: true,
      ).saveWorkout(payload),
      const SavedWorkout('uuid-1'),
    );
    expect(calls.single.method, 'saveDive');
    expect((calls.single.arguments as Map)['diveId'], 'd1');
  });

  test(
    'sends fractional active kcal once with the original dive and series',
    () async {
      handle(
        (_) async => {
          'uuid': 'owned-workout',
          'holdsEnergy': true,
          'activeKilocalories': 275.6,
        },
      );
      final service = HealthKitExportService(isPlatformSupported: true);
      final withEnergy = payload.copyWith(
        activeKilocalories: 275.6,
        depth: const [WorkoutSample(0, 12)],
      );
      expect(
        await service.saveWorkout(withEnergy),
        const SavedWorkout(
          'owned-workout',
          holdsEnergy: true,
          activeKilocalories: 275.6,
        ),
      );
      expect(calls.single.method, 'saveDive');
      final args = calls.single.arguments as Map;
      expect(args['activeKilocalories'], 275.6);
      expect(args['diveId'], 'd1');
      expect(args['syncVersion'], 5);
      expect((args['depth'] as Map)['values'], [12.0]);
      expect(
        payload.toChannelArguments(),
        isNot(contains('activeKilocalories')),
      );
    },
  );

  test('turns a platform error into a HealthExportException', () async {
    handle((_) async => throw PlatformException(code: 'notAuthorized'));

    expect(
      () => HealthKitExportService(
        isPlatformSupported: true,
      ).saveWorkout(payload),
      throwsA(
        isA<HealthExportException>().having(
          (e) => e.code,
          'code',
          'notAuthorized',
        ),
      ),
    );
  });

  test('checks whether it may save without asking', () async {
    handle((_) async => true);

    expect(
      await HealthKitExportService(isPlatformSupported: true).canSave(),
      isTrue,
    );
    expect(calls.single.method, 'canSave');
  });

  test('deletes by dive id', () async {
    handle((_) async => true);

    expect(
      await HealthKitExportService(
        isPlatformSupported: true,
      ).deleteWorkout('d1'),
      isTrue,
    );
    expect(calls.single.method, 'deleteDive');
    expect(calls.single.arguments, {'diveId': 'd1', 'mayHoldEnergy': true});
  });

  test('says when a dive never had energy saved', () async {
    handle((_) async => true);

    await HealthKitExportService(
      isPlatformSupported: true,
    ).deleteWorkout('d1', mayHoldEnergy: false);
    expect(calls.single.arguments, {'diveId': 'd1', 'mayHoldEnergy': false});
  });

  test('asks about active energy apart from workouts', () async {
    handle((call) async => call.method == 'canSave');
    final service = HealthKitExportService(isPlatformSupported: true);

    expect(await service.canSave(), isTrue);
    expect(await service.canSaveEnergy(), isFalse);
    expect(calls.map((c) => c.method), ['canSave', 'canSaveEnergy']);
  });

  test('passes on the version Health holds with other calories', () async {
    handle(
      (_) async =>
          throw PlatformException(code: 'energyVersionConflict', details: 9),
    );

    expect(
      () => HealthKitExportService(
        isPlatformSupported: true,
      ).saveWorkout(payload),
      throwsA(
        isA<HealthExportException>().having(
          (e) => e.heldVersion,
          'heldVersion',
          9,
        ),
      ),
    );
  });

  test('reports no Apple Health off iOS, without asking', () async {
    handle((_) async => true);
    final service = HealthKitExportService(isPlatformSupported: false);

    expect(await service.isAvailable(), isFalse);
    expect(await service.requestAuthorization(), isFalse);
    expect(await service.canSave(), isFalse);
    expect(
      () => service.saveWorkout(payload),
      throwsA(isA<HealthExportException>()),
    );
    expect(calls, isEmpty);
  });

  test('reports no Apple Health when the channel is missing', () async {
    final service = HealthKitExportService(isPlatformSupported: true);

    expect(await service.isAvailable(), isFalse);
    expect(await service.requestAuthorization(), isFalse);
    expect(await service.canSave(), isFalse);
    expect(
      () => service.saveWorkout(payload),
      throwsA(
        isA<HealthExportException>().having(
          (e) => e.code,
          'code',
          'unavailable',
        ),
      ),
    );
  });

  test('asks the channel whether Health is there and allowed', () async {
    handle((_) async => true);
    final service = HealthKitExportService(isPlatformSupported: true);

    expect(await service.isAvailable(), isTrue);
    expect(await service.requestAuthorization(), isTrue);
    expect(calls.map((c) => c.method), ['isAvailable', 'requestAuthorization']);
  });

  test('reads no answer from the channel as no', () async {
    handle((_) async => null);
    final service = HealthKitExportService(isPlatformSupported: true);

    expect(await service.isAvailable(), isFalse);
    expect(await service.requestAuthorization(), isFalse);
    expect(await service.canSave(), isFalse);
    expect(await service.deleteWorkout('d1'), isFalse);
  });

  test('reads a platform error from the channel as no', () async {
    handle((_) async => throw PlatformException(code: 'boom'));
    final service = HealthKitExportService(isPlatformSupported: true);

    expect(await service.isAvailable(), isFalse);
    expect(await service.requestAuthorization(), isFalse);
    expect(await service.canSave(), isFalse);
  });

  test('fails a save that returns no workout', () async {
    handle((_) async => null);

    expect(
      () => HealthKitExportService(
        isPlatformSupported: true,
      ).saveWorkout(payload),
      throwsA(
        isA<HealthExportException>().having(
          (e) => e.code,
          'code',
          'saveFailed',
        ),
      ),
    );
  });
}
