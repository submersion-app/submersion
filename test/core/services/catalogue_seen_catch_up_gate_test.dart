import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/catalogue_seen_catch_up_gate.dart';

/// When the one-time catch-up of what the diver saw may run (issue #5218):
/// once the catalogue is read, and with sync set up only after a pull has
/// completed in this session, so it never writes over an answer given on
/// another device.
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
    gate.syncEnabled(false);
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('waits for a completed pull', () async {
    gate.syncEnabled(true);
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, isEmpty);
    gate.pullCompleted();
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('a sync turned off and on again waits for a new pull', () async {
    gate.syncEnabled(true);
    gate.pullCompleted();
    gate.syncEnabled(false);
    gate.syncEnabled(true);
    gate.catalogueRead('v1');
    await gate.idle;
    // The pull before belonged to the sync that was turned off.
    expect(runs, isEmpty);
    gate.pullCompleted();
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('waits for the catalogue', () async {
    gate.syncEnabled(true);
    gate.pullCompleted();
    await gate.idle;
    expect(runs, isEmpty);
    gate.catalogueRead('v1');
    await gate.idle;
    expect(runs, ['v1']);
  });

  test('runs again after each later pull and for a new catalogue', () async {
    gate.syncEnabled(false);
    gate.catalogueRead('v1');
    gate.pullCompleted();
    gate.catalogueRead('v2');
    await gate.idle;
    expect(runs, ['v1', 'v1', 'v2']);
  });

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
    failing.syncEnabled(false);
    failing.catalogueRead('v1');
    failing.catalogueRead('v2');
    await failing.idle;
    expect(runs, ['v2']);
  });
}
