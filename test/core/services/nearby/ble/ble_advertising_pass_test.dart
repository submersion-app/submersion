import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/ble_advertising_pass.dart';

void main() {
  test('a failed pass fails for every caller, whichever guarded zone each '
      'one is in', () async {
    // On Linux a device's first write is handled in the zone the bus was
    // opened in, and the link's own refresh runs outside it. An error future
    // shared by both would never answer one of them.
    final radio = Completer<void>();
    final pass = BleAdvertisingPass(
      isDue: () => true,
      advertise: () async {
        await radio.future;
        throw StateError('refused');
      },
      withdraw: () async {},
    );

    final inside = Completer<Object>();
    final uncaught = <Object>[];
    runZonedGuarded(() async {
      try {
        await pass.run();
      } on Object catch (e) {
        inside.complete(e);
      }
    }, (e, _) => uncaught.add(e));
    final outside = pass.run();
    radio.complete();

    await expectLater(
      outside.timeout(const Duration(seconds: 2)),
      throwsStateError,
    );
    expect(await inside.future, isStateError);
    expect(uncaught, isEmpty);
  });
}
