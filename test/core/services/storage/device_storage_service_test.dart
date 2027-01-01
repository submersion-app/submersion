import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/storage/device_storage_ffi.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.submersion/device_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  void answer(Object? Function(MethodCall call) reply) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return reply(call);
    });
  }

  setUp(() => calls = []);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('space', () {
    test('decodes the channel answer on Apple and Android', () async {
      answer((_) => {'free': 5, 'total': 9});

      for (final host in [DeviceStorageHost.apple, DeviceStorageHost.android]) {
        final space = await DeviceStorageService(host: host).space('/data');
        expect(space, (free: 5, total: 9));
      }
      expect(calls.map((c) => c.arguments), everyElement({'path': '/data'}));
    });

    test('a platform failure reads as unknown', () async {
      answer((_) => throw PlatformException(code: 'io'));

      final space = await DeviceStorageService(
        host: DeviceStorageHost.apple,
      ).space('/data');

      expect(space, isNull);
    });

    test('a malformed answer reads as unknown', () async {
      answer((_) => {'free': 'lots'});

      final space = await DeviceStorageService(
        host: DeviceStorageHost.android,
      ).space('/data');

      expect(space, isNull);
    });

    test('desktop asks the FFI reader, never the channel', () async {
      answer((_) => fail('desktop must not use the channel'));

      final space = await DeviceStorageService(
        host: DeviceStorageHost.ffi,
        ffiSpace: (path) => (free: 7, total: 11),
      ).space('/data');

      expect(space, (free: 7, total: 11));
    });

    test('the web knows nothing', () async {
      final space = await DeviceStorageService(
        host: DeviceStorageHost.web,
      ).space('/data');

      expect(space, isNull);
    });
  });

  group('excludeFromBackup', () {
    test('Apple marks the directory through the channel', () async {
      answer((_) => null);

      await DeviceStorageService(
        host: DeviceStorageHost.apple,
      ).excludeFromBackup('/x');

      expect(calls.single.method, 'excludeFromBackup');
      expect(calls.single.arguments, {'path': '/x'});
    });

    test('Android relies on its backup rules and skips the call', () async {
      answer((_) => fail('Android must not call the channel'));

      await DeviceStorageService(
        host: DeviceStorageHost.android,
      ).excludeFromBackup('/x');

      expect(calls, isEmpty);
    });

    test('a failure is swallowed', () async {
      answer((_) => throw PlatformException(code: 'io'));

      await DeviceStorageService(
        host: DeviceStorageHost.apple,
      ).excludeFromBackup('/x');

      expect(calls, hasLength(1));
    });
  });

  test(
    'the Linux FFI reader reports a real volume',
    () {
      final space = readFfiSpace(Directory.systemTemp.path);

      expect(space, isNotNull);
      expect(space!.total, greaterThan(0));
      expect(space.free, inInclusiveRange(0, space.total));
    },
    skip: Platform.isLinux || Platform.isWindows
        ? false
        : 'FFI free space is read only on Linux and Windows',
  );
}
