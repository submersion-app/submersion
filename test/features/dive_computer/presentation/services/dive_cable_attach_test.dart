import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_computer/presentation/services/dive_cable_attach_dispatcher.dart';
import 'package:submersion/features/dive_computer/presentation/services/dive_cable_attach_source.dart';
import 'package:submersion/features/dive_computer/presentation/services/open_dive_cable_import.dart';

class _FakeSource implements DiveCableAttachSource {
  final controller = StreamController<AttachedDiveCable>.broadcast();
  final released = <AttachedDiveCable>[];

  @override
  Stream<AttachedDiveCable> get attached => controller.stream;

  @override
  void opened(AttachedDiveCable cable) => released.add(cable);
}

const _suunto = AttachedDiveCable(vendorId: 0x0403, productId: 0xF680);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DiveCableAttachDispatcher', () {
    late _FakeSource source;
    late List<AttachedDiveCable> opened;
    late DiveCableAttachDispatcher dispatcher;

    setUp(() {
      source = _FakeSource();
      opened = [];
      dispatcher = DiveCableAttachDispatcher(
        source: source,
        open: (cable) async => opened.add(cable),
      )..start();
    });
    tearDown(() async {
      await dispatcher.dispose();
      await source.controller.close();
    });

    Future<void> plugIn(AttachedDiveCable cable) async {
      source.controller.add(cable);
      await Future<void>.delayed(Duration.zero);
    }

    test('a cable opens the import screen once the app is ready', () async {
      dispatcher.setReady(true);
      await plugIn(_suunto);
      expect(opened, [_suunto]);
    });

    test('a cable that launched the app waits for it to be ready', () async {
      await plugIn(_suunto);
      expect(opened, isEmpty);
      dispatcher.setReady(true);
      expect(opened, [_suunto]);
      // Ready again later does not replay it.
      dispatcher.setReady(false);
      dispatcher.setReady(true);
      expect(opened, [_suunto]);
    });

    test('a cable is released to the handler once its screen opens', () async {
      await plugIn(_suunto);
      expect(source.released, isEmpty, reason: 'still waiting for setup');
      dispatcher.setReady(true);
      expect(source.released, [_suunto]);
    });

    test('the same attach delivered twice opens once', () async {
      const pushed = AttachedDiveCable(
        vendorId: 0x0403,
        productId: 0xF680,
        attachId: 2,
      );
      dispatcher.setReady(true);
      await plugIn(pushed);
      await plugIn(pushed);
      expect(opened, [pushed]);
    });

    test('only the latest of several early cables opens', () async {
      const other = AttachedDiveCable(vendorId: 0x10C4, productId: 0xEA60);
      await plugIn(_suunto);
      await plugIn(other);
      dispatcher.setReady(true);
      expect(opened, [other]);
    });

    test('a failed open does not stop the next cable', () async {
      var calls = 0;
      final failing = DiveCableAttachDispatcher(
        source: source,
        open: (cable) async {
          calls++;
          if (calls == 1) throw StateError('no navigator');
        },
      )..start();
      failing.setReady(true);
      await plugIn(_suunto);
      await plugIn(_suunto);
      expect(calls, 2);
      await failing.dispose();
    });
  });

  group('AttachedDiveCable.fromChannel', () {
    test('reads the Android map', () {
      expect(
        AttachedDiveCable.fromChannel({
          'vendorId': 0x0403,
          'productId': 0xF680,
          'productName': 'Suunto USB',
          'attachId': 3,
        }),
        const AttachedDiveCable(
          vendorId: 0x0403,
          productId: 0xF680,
          productName: 'Suunto USB',
          attachId: 3,
        ),
      );
    });

    test('a blank name is no name, and junk is no cable', () {
      expect(
        AttachedDiveCable.fromChannel({
          'vendorId': 1,
          'productId': 2,
          'productName': ' ',
        })!.productName,
        isNull,
      );
      expect(AttachedDiveCable.fromChannel(null), isNull);
      expect(AttachedDiveCable.fromChannel({'vendorId': 'x'}), isNull);
    });
  });

  group('MethodChannelDiveCableAttachSource', () {
    const channel = MethodChannel(
      MethodChannelDiveCableAttachSource.channelName,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('emits the launch cable, then cables plugged in later', () async {
      var takes = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'pendingCable');
        takes++;
        return {'vendorId': 0x0403, 'productId': 0xF680};
      });
      final source = MethodChannelDiveCableAttachSource(channel);
      final cables = <AttachedDiveCable>[];
      final subscription = source.attached.listen(cables.add);
      await Future<void>.delayed(Duration.zero);
      expect(cables, [_suunto]);
      expect(takes, 1);

      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('cableAttached', {
            'vendorId': 0x04B8,
            'productId': 0x0521,
          }),
        ),
        (_) {},
      );
      expect(cables.last.productId, 0x0521);
      await subscription.cancel();
    });

    test('opened releases the cable by its attach id', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      final source = MethodChannelDiveCableAttachSource(channel);
      source.opened(_suunto);
      source.opened(
        const AttachedDiveCable(
          vendorId: 0x0403,
          productId: 0xF680,
          attachId: 7,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(1), reason: 'no id, nothing to release');
      expect(calls.single.method, 'cableOpened');
      expect(calls.single.arguments, {'attachId': 7});
    });

    test('no launch cable emits nothing', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      final cables = <AttachedDiveCable>[];
      final subscription = MethodChannelDiveCableAttachSource(
        channel,
      ).attached.listen(cables.add);
      await Future<void>.delayed(Duration.zero);
      expect(cables, isEmpty);
      await subscription.cancel();
    });
  });

  group('isDiveComputerTransferLocation', () {
    bool at(String location) =>
        isDiveComputerTransferLocation(Uri.parse(location));

    test('pages that already use a dive computer', () {
      expect(at('/dive-computers/discover'), isTrue);
      expect(at('/dive-computers/abc/download?forceFull=1'), isTrue);
      expect(at('/transfer?selected=computers'), isTrue);
    });

    test('anywhere else', () {
      expect(at('/dashboard'), isFalse);
      expect(at('/transfer'), isFalse);
      expect(at('/transfer?selected=import'), isFalse);
      expect(at('/dive-computers'), isFalse);
      expect(at('/dive-computers/abc'), isFalse);
    });
  });
}
