import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/ble_nearby_carrier.dart';
import 'package:submersion/core/services/nearby/nearby_carrier.dart';

import '../../../../support/fake_ble_radio.dart';

/// Whether the carrier says other devices can find this one (issue #3732).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeApplePeripheralManager peripheral;
  late BleNearbyCarrier carrier;
  late List<bool> changes;

  setUp(() {
    peripheral = FakeApplePeripheralManager()..powerOn();
    useFakeBleRadio(peripheral: peripheral);
    carrier = BleNearbyCarrier(canAdvertise: true, needsPermission: false);
    addTearDown(carrier.dispose);
    changes = [];
    final sub = carrier.findableChanges.listen(changes.add);
    addTearDown(sub.cancel);
  });

  test('a computer that cannot be found says so once, and says when it can '
      'again', () async {
    expect(carrier.isFindable, isTrue, reason: 'nothing has failed yet');

    peripheral.failStart = const NearbyNotFindable('no LE advertising');
    for (var refresh = 0; refresh < 2; refresh++) {
      await expectLater(
        carrier.startAdvertising(),
        throwsA(isA<NearbyNotFindable>()),
      );
    }
    expect(carrier.isFindable, isFalse);
    await pumpEventQueue();
    expect(changes, [false]);

    peripheral.failStart = null;
    await carrier.startAdvertising();
    expect(carrier.isFindable, isTrue);
    await pumpEventQueue();
    expect(changes, [false, true]);
  });

  test('any other failure says nothing about this computer', () async {
    peripheral.failStart = StateError('Bluetooth is off');
    await expectLater(carrier.startAdvertising(), throwsStateError);
    expect(carrier.isFindable, isTrue);
    await pumpEventQueue();
    expect(changes, isEmpty);
  });

  test('a start that works is not a change', () async {
    await carrier.startAdvertising();
    await pumpEventQueue();
    expect(changes, isEmpty);
  });

  test('a platform that cannot host the service is not findable', () {
    final scanner = BleNearbyCarrier(canAdvertise: false);
    addTearDown(scanner.dispose);
    expect(scanner.isFindable, isFalse);
  });
}
