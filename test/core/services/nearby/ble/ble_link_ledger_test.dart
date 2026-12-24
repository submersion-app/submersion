import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/nearby/ble/ble_link_ledger.dart';

void main() {
  const a = 'aa:aa:aa:aa:aa:aa';
  const b = 'bb:bb:bb:bb:bb:bb';

  late BleLinkLedger ledger;

  setUp(() => ledger = BleLinkLedger());

  test('two links to one device need two closes', () {
    ledger
      ..opened(a)
      ..opened(a)
      ..closed(a);
    expect(ledger.hasLink(a), isTrue);
    expect(ledger.isEmpty, isFalse);

    ledger.closed(a);
    expect(ledger.hasLink(a), isFalse);
    expect(ledger.isEmpty, isTrue);
  });

  test('devices are counted apart, and an address in any case is one '
      'device', () {
    ledger
      ..opened(a.toUpperCase())
      ..opened(b);
    expect(ledger.hasLink(a), isTrue);
    ledger.closed(b);
    expect(ledger.hasLink(a), isTrue);
    expect(ledger.hasLink(b), isFalse);
  });

  test('a held disconnect is due once, at the last close', () {
    ledger
      ..opened(a)
      ..holdDisconnect(a);
    expect(ledger.takeHeldDisconnect(a), isFalse, reason: 'still linked');

    ledger.closed(a);
    expect(ledger.takeHeldDisconnect(b), isFalse);
    expect(ledger.takeHeldDisconnect(a), isTrue);
    expect(ledger.takeHeldDisconnect(a), isFalse);
  });

  test('a released disconnect is not due', () {
    ledger
      ..opened(a)
      ..holdDisconnect(a)
      ..releaseHold(a)
      ..closed(a);
    expect(ledger.takeHeldDisconnect(a), isFalse);
  });

  group('a disconnect under way', () {
    const patience = Duration(seconds: 5);

    test('is waited for by its device alone', () async {
      final disconnect = Completer<void>();
      unawaited(ledger.disconnecting(a, disconnect.future));
      expect(await ledger.disconnected(b, within: patience), isTrue);

      var through = false;
      final wait = ledger
          .disconnected(a.toUpperCase(), within: patience)
          .then((_) => through = true);
      await pumpEventQueue();
      expect(through, isFalse);

      disconnect.complete();
      await wait;
      expect(await ledger.disconnected(a, within: Duration.zero), isTrue);
    });

    test('that fails is through as well', () async {
      final disconnect = Completer<void>();
      final reported = ledger.disconnecting(a, disconnect.future);
      final wait = ledger.disconnected(a, within: patience);
      disconnect.completeError(StateError('already gone'));
      await expectLater(reported, throwsStateError);
      expect(await wait, isTrue);
    });

    test('is not waited for without end, and is then not through', () async {
      unawaited(ledger.disconnecting(a, Completer<void>().future));
      expect(
        await ledger.disconnected(a, within: const Duration(milliseconds: 1)),
        isFalse,
      );
    });

    test('does not count as through while a later one runs', () async {
      final first = Completer<void>();
      final second = Completer<void>();
      unawaited(ledger.disconnecting(a, first.future));
      unawaited(ledger.disconnecting(a, second.future));
      first.complete();
      await pumpEventQueue();

      var through = false;
      final wait = ledger
          .disconnected(a, within: patience)
          .then((_) => through = true);
      await pumpEventQueue();
      expect(through, isFalse);
      second.complete();
      await wait;
    });
  });
}
