import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/catalogue_seen_catch_up_gate.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

import '../../helpers/global_test_defaults.dart';

/// When the one-time catch-up of what the diver saw may run (issue #5218):
/// once the catalogue is read and the sync the device is on is known, and
/// with sync set up only after a pull of that sync has completed in this
/// session, so it never writes over an answer given on another device.
void main() {
  late List<String> runs;
  late CatalogueSeenCatchUpGate<String> gate;

  setUp(() {
    runs = [];
    gate = CatalogueSeenCatchUpGate<String>((catalogue) async {
      runs.add(catalogue);
      return 1;
    });
  });

  test('runs at once with sync off', () async {
    gate.syncIdentity('');
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('never runs in a view-only browser', () async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    gate.syncIdentity('');
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, isEmpty);
  });

  test('waits until the sync is known', () async {
    // At launch the last provider is still being restored.
    gate.syncIdentity(null);
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, isEmpty);
    gate.syncIdentity('dropbox|a');
    await gate.idle;
    expect(runs, isEmpty);
    gate.pullCompleted('dropbox|a');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('waits for a completed pull', () async {
    gate.syncIdentity('dropbox|a');
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, isEmpty);
    gate.pullCompleted('dropbox|a');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('a sync turned off and on again waits for a new pull', () async {
    gate.syncIdentity('dropbox|a');
    gate.pullCompleted('dropbox|a');
    gate.syncIdentity('');
    gate.syncIdentity('dropbox|a');
    gate.catalogueRead('v1');
    await gate.idle;
    // The pull before belonged to the sync that was turned off.
    expect(runs, isEmpty);
    gate.pullCompleted('dropbox|a');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('another account on the same provider waits for its own pull', () async {
    gate.syncIdentity('s3|a');
    gate.pullCompleted('s3|a');
    gate.syncIdentity('s3|b');
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, isEmpty);
    gate.pullCompleted('s3|b');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('a pull of another account does not count', () async {
    gate.syncIdentity('s3|b');
    gate.catalogueRead('v1');
    // A sync of the account before finishes after the switch.
    gate.pullCompleted('s3|a');
    await gate.idle;
    expect(runs, isEmpty);
    gate.pullCompleted('s3|b');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('a run queued before the sync changed does not start', () async {
    gate.syncIdentity('');
    gate.catalogueRead('v1');
    // Before the queued run starts, the device turns out to be on a sync
    // (the last provider finished restoring at launch).
    gate.syncIdentity('dropbox|a');
    await gate.idle;
    expect(runs, isEmpty);
  });

  test('waits for the catalogue', () async {
    gate.syncIdentity('dropbox|a');
    gate.pullCompleted('dropbox|a');
    await gate.idle;
    expect(runs, isEmpty);
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('runs again after a later pull and for a new catalogue', () async {
    gate.syncIdentity('');
    gate.catalogueRead('v1');
    await gate.idle;
    gate.pullCompleted('');
    await gate.idle;
    gate.catalogueRead('v2');
    await gate.idle;
    expect(runs, ['v1', 'v1', 'v2']);
  });

  test(
    'requests made while a run waits join it, with the newest catalogue',
    () async {
      gate.syncIdentity('');
      gate.catalogueRead('v1');
      gate.pullCompleted('');
      gate.catalogueRead('v2');
      await gate.idle;
      expect(runs, ['v2']);
    },
  );

  test('a failing run does not stop the next', () async {
    var first = true;
    final failing = CatalogueSeenCatchUpGate<String>((catalogue) async {
      if (first) {
        first = false;
        throw StateError('locked');
      }
      runs.add(catalogue);
      return 1;
    });
    failing.syncIdentity('');
    failing.catalogueRead('v1');
    await failing.idle;
    failing.catalogueRead('v2');
    await failing.idle;
    expect(runs, ['v2']);
  });
}
