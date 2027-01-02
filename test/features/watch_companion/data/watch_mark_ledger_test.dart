import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/watch_companion/data/services/watch_mark_ledger.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('remembers which dive a mark went to', () async {
    final ledger = WatchMarkLedger(prefs);
    expect(ledger.has('e1'), isFalse);
    expect(ledger.diveFor('e1'), isNull);

    await ledger.record('e1', 'dive-1');

    expect(ledger.has('e1'), isTrue);
    expect(ledger.diveFor('e1'), 'dive-1');
  });

  test('remembers a mark that went to no dive', () async {
    final ledger = WatchMarkLedger(prefs);
    await ledger.record('s9', null);

    expect(ledger.has('s9'), isTrue);
    expect(ledger.diveFor('s9'), isNull);
  });

  test('survives a relaunch', () async {
    await WatchMarkLedger(prefs).record('e1', 'dive-1');

    final relaunched = WatchMarkLedger(prefs);
    expect(relaunched.has('e1'), isTrue);
    expect(relaunched.diveFor('e1'), 'dive-1');
  });

  test('keeps only the newest entries', () async {
    final ledger = WatchMarkLedger(prefs);
    for (var i = 0; i < WatchMarkLedger.kept + 5; i++) {
      await ledger.record('m$i', 'dive-$i');
    }

    expect(ledger.has('m0'), isFalse);
    expect(ledger.has('m4'), isFalse);
    expect(ledger.has('m5'), isTrue);
    expect(ledger.diveFor('m${WatchMarkLedger.kept + 4}'), isNotNull);
    expect(WatchMarkLedger(prefs).has('m${WatchMarkLedger.kept + 4}'), isTrue);
  });

  test('a stored value nothing can read starts an empty ledger', () async {
    await prefs.setString(WatchMarkLedger.prefsKey, 'not json');

    final ledger = WatchMarkLedger(prefs);
    expect(ledger.has('e1'), isFalse);
    await ledger.record('e1', 'dive-1');
    expect(WatchMarkLedger(prefs).diveFor('e1'), 'dive-1');
  });
}
