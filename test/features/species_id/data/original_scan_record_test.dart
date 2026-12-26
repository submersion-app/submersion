import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';

/// Which scans read a server video's original (issue #6158).
void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('a scan of an original is still known after a restart', () async {
    await OriginalScanRecord(prefs).started('r1', original: true);
    await OriginalScanRecord(prefs).started('r2', original: false);
    final reopened = OriginalScanRecord(prefs);
    expect(reopened.contains('r1'), isTrue);
    expect(reopened.contains('r2'), isFalse);
  });

  test('a scan replaced by another is forgotten', () async {
    final record = OriginalScanRecord(prefs);
    await record.started('r1', original: true);
    await record.started('r2', original: true);
    await record.replaced('r1');
    expect(record.contains('r1'), isFalse);
    expect(OriginalScanRecord(prefs).contains('r1'), isFalse);
    expect(OriginalScanRecord(prefs).contains('r2'), isTrue);
  });

  test('which version a scan read is known only once it was told', () async {
    final record = OriginalScanRecord(prefs);
    await record.started('r1', original: true, hasOriginal: true);
    await record.started('r2', original: false, hasOriginal: true);
    // One with a single version has nothing to tell apart.
    await record.started('r3', original: false);
    final reopened = OriginalScanRecord(prefs);
    expect(reopened.knows('r1'), isTrue);
    expect(reopened.knows('r2'), isTrue);
    expect(reopened.contains('r2'), isFalse);
    expect(reopened.knows('r3'), isFalse);
    // An earlier version of the app gave some scans no id at all.
    expect(reopened.knows(null), isFalse);

    await reopened.replaced('r2');
    expect(OriginalScanRecord(prefs).knows('r2'), isFalse);
  });

  test('a run with no id was not a scan of an original', () {
    expect(OriginalScanRecord(prefs).contains(null), isFalse);
  });

  test('a change is seen before it is stored', () {
    final record = OriginalScanRecord(prefs);
    unawaited(record.started('r1', original: true));
    expect(record.contains('r1'), isTrue);
  });
}
