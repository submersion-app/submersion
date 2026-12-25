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

  test('a run with no id was not a scan of an original', () {
    expect(OriginalScanRecord(prefs).contains(null), isFalse);
  });

  test('a change is seen at once, and told', () {
    final record = OriginalScanRecord(prefs);
    var told = 0;
    record.addListener(() => told++);
    record.started('r1', original: true);
    expect(record.contains('r1'), isTrue);
    expect(told, 1);
    record.started('r2', original: false);
    record.replaced(null);
    expect(told, 1);
  });
}
