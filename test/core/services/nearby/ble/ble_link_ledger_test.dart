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
}
