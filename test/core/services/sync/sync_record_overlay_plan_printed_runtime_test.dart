// Issue #5240. A peer below v411 sends no printed runtime with a plan.
// Keeping ours when the peer changed the plan's runtime would show the old
// plan's figure in the saved plans lists, so the plan lands with none and
// the lists round its total until it is next saved here.
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/sync/sync_record_overlay.dart';

void main() {
  const local = {
    'id': 'p1',
    'summaryRuntimeSeconds': 666,
    'summaryPrintedRuntimeMinutes': 12,
  };

  test('a changed runtime from an older peer clears the printed one', () {
    final merged = overlayOntoLocal('divePlans', {
      'id': 'p1',
      'summaryRuntimeSeconds': 3600,
    }, local);
    expect(merged['summaryRuntimeSeconds'], 3600);
    expect(merged['summaryPrintedRuntimeMinutes'], isNull);
  });

  test('a cleared runtime from an older peer clears the printed one', () {
    final merged = overlayOntoLocal('divePlans', {
      'id': 'p1',
      'summaryRuntimeSeconds': null,
    }, local);
    expect(merged['summaryPrintedRuntimeMinutes'], isNull);
  });

  test('an unchanged runtime from an older peer keeps ours', () {
    final merged = overlayOntoLocal('divePlans', {
      'id': 'p1',
      'name': 'Renamed',
      'summaryRuntimeSeconds': 666,
    }, local);
    expect(merged['summaryPrintedRuntimeMinutes'], 12);
  });

  test("a current peer's printed runtime wins as sent", () {
    final merged = overlayOntoLocal('divePlans', {
      'id': 'p1',
      'summaryRuntimeSeconds': 3600,
      'summaryPrintedRuntimeMinutes': 61,
    }, local);
    expect(merged['summaryPrintedRuntimeMinutes'], 61);
  });
}
